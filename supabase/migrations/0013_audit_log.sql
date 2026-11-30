-- ════════════════════════════════════════════════════════════════════
--  Log imutável de alterações (auditoria). Rode no SQL Editor depois do 0012. Idempotente.
--
--   • audit_log — quem fez o quê, quando e em qual hotel. Gravado automaticamente pelo banco
--     (triggers), então vale para o painel, a Edge Function de convite e o SQL Editor.
--   • Imutável: UPDATE, DELETE e TRUNCATE na tabela são recusados para todos — inclusive o
--     super admin e o service_role. Nada apaga o log (nem apagar o hotel).
--   • Cadeia de hashes: cada linha guarda o SHA-256 da anterior + o próprio conteúdo. Se alguém com
--     acesso de dono do banco desligar a trava e mexer numa linha, a verificação no /painel acusa
--     a partir de qual registro a cadeia quebrou.
--   • O que é registrado: criar/renomear/apagar hotel, vitrine, fuso, edições do conteúdo (no máx.
--     1 registro a cada 15 min por pessoa e hotel — o detalhe fica no histórico de versões),
--     convites/troca de cargo/remoção de admins, admins da plataforma, reset de 2FA e exclusão
--     de estatísticas.
--   • Só o super admin lê (no /painel, card "Registro de alterações").
-- ════════════════════════════════════════════════════════════════════

create or replace function public.app_schema_version()
returns int language sql immutable as $$ select 13 $$;
grant execute on function public.app_schema_version() to anon, authenticated;

-- ── Tabela ──────────────────────────────────────────────────────────
create table if not exists public.audit_log (
  seq          bigint primary key,                  -- ordem da cadeia (sem buracos)
  ts           timestamptz not null default now(),
  actor        uuid,                                -- null = sistema / SQL Editor
  actor_email  text,
  hotel_id     text,                                -- sem FK: o registro sobrevive ao hotel apagado
  action       text not null,
  target       text,
  details      jsonb not null default '{}',
  prev_hash    text not null,
  hash         text not null
);
create index if not exists audit_log_hotel on public.audit_log (hotel_id, seq desc);
alter table public.audit_log enable row level security;
revoke all on public.audit_log from public, anon, authenticated;

-- Conteúdo que entra no hash (texto estável: horário em UTC, jsonb normalizado).
create or replace function public.audit_row_hash(r public.audit_log)
returns text
language sql immutable set search_path = public
as $$
  select encode(sha256(convert_to(concat_ws('|',
    r.prev_hash, r.seq, to_char(r.ts at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US'),
    coalesce(r.actor::text, ''), coalesce(r.actor_email, ''), coalesce(r.hotel_id, ''),
    r.action, coalesce(r.target, ''), r.details::text), 'UTF8')), 'hex')
$$;

-- Toda inserção passa por aqui: numera, encadeia e calcula o hash (ignora o que vier preenchido).
create or replace function public.audit_log_chain()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare last public.audit_log%rowtype;
begin
  perform pg_advisory_xact_lock(hashtext('public.audit_log'));
  select * into last from public.audit_log order by seq desc limit 1;
  new.seq := coalesce(last.seq, 0) + 1;
  new.ts := now();
  new.prev_hash := coalesce(last.hash, repeat('0', 64));
  new.hash := public.audit_row_hash(new);
  return new;
end $$;

create or replace function public.audit_log_immutable()
returns trigger
language plpgsql
as $$
begin
  raise exception 'O registro de alterações é imutável: não pode ser alterado nem apagado.'
    using errcode = '42501';
end $$;

drop trigger if exists audit_log_chain on public.audit_log;
create trigger audit_log_chain before insert on public.audit_log
  for each row execute function public.audit_log_chain();
drop trigger if exists audit_log_no_update on public.audit_log;
create trigger audit_log_no_update before update or delete on public.audit_log
  for each row execute function public.audit_log_immutable();
drop trigger if exists audit_log_no_truncate on public.audit_log;
create trigger audit_log_no_truncate before truncate on public.audit_log
  for each statement execute function public.audit_log_immutable();

-- Grava um registro com quem está logado agora.
create or replace function public.audit(p_action text, p_hotel text, p_target text default null, p_details jsonb default '{}')
returns void
language plpgsql security definer set search_path = public, auth
as $$
declare uid uuid := auth.uid();
begin
  insert into public.audit_log (seq, actor, actor_email, hotel_id, action, target, details, prev_hash, hash)
  values (0, uid, (select email from auth.users where id = uid), p_hotel, p_action, p_target,
          coalesce(p_details, '{}'), '', '');
end $$;
revoke all on function public.audit(text, text, text, jsonb) from public, anon, authenticated;
revoke all on function public.audit_row_hash(public.audit_log) from public, anon, authenticated;

-- ── O que dispara registro ──────────────────────────────────────────
create or replace function public.audit_hotels()
returns trigger
language plpgsql security definer set search_path = public, auth
as $$
begin
  if tg_op = 'INSERT' then
    perform public.audit('hotel.create', new.id, new.name);
  elsif tg_op = 'DELETE' then
    perform public.audit('hotel.delete', old.id, old.name);
  else
    if new.name is distinct from old.name then
      perform public.audit('hotel.rename', new.id, new.name, jsonb_build_object('antes', old.name));
    end if;
    if new.listed is distinct from old.listed then
      perform public.audit(case when new.listed then 'hotel.listed_on' else 'hotel.listed_off' end, new.id);
    end if;
    if new.timezone is distinct from old.timezone then
      perform public.audit('hotel.timezone', new.id, new.timezone, jsonb_build_object('antes', old.timezone));
    end if;
    if new.config is distinct from old.config and not exists (
      select 1 from public.audit_log l
      where l.hotel_id = new.id and l.action = 'hotel.config'
        and l.actor is not distinct from auth.uid() and l.ts > now() - interval '15 minutes'
    ) then
      perform public.audit('hotel.config', new.id, null, jsonb_build_object(
        'kb', round(coalesce(octet_length(new.config::text), 0) / 1024.0, 1)));
    end if;
  end if;
  return null;
end $$;

drop trigger if exists audit_hotels on public.hotels;
create trigger audit_hotels after insert or update or delete on public.hotels
  for each row execute function public.audit_hotels();

create or replace function public.audit_hotel_admins()
returns trigger
language plpgsql security definer set search_path = public, auth
as $$
declare
  r public.hotel_admins%rowtype := coalesce(new, old);
  who text := (select email from auth.users where id = r.user_id);
begin
  if tg_op = 'INSERT' then
    perform public.audit('admin.add', r.hotel_id, who, jsonb_build_object('papel', new.role));
  elsif tg_op = 'DELETE' then
    perform public.audit('admin.remove', r.hotel_id, who, jsonb_build_object('papel', old.role));
  elsif new.role is distinct from old.role then
    perform public.audit('admin.role', r.hotel_id, who, jsonb_build_object('antes', old.role, 'papel', new.role));
  end if;
  return null;
end $$;

drop trigger if exists audit_hotel_admins on public.hotel_admins;
create trigger audit_hotel_admins after insert or update or delete on public.hotel_admins
  for each row execute function public.audit_hotel_admins();

create or replace function public.audit_platform_admins()
returns trigger
language plpgsql security definer set search_path = public, auth
as $$
declare r public.platform_admins%rowtype := coalesce(new, old);
begin
  perform public.audit(case when tg_op = 'INSERT' then 'platform_admin.add' else 'platform_admin.remove' end,
                       null, (select email from auth.users where id = r.user_id));
  return null;
end $$;

drop trigger if exists audit_platform_admins on public.platform_admins;
create trigger audit_platform_admins after insert or delete on public.platform_admins
  for each row execute function public.audit_platform_admins();

-- Exclusão de estatísticas pelo painel do hotel (a limpeza automática diária não é registrada).
create or replace function public.audit_analytics_delete()
returns trigger
language plpgsql security definer set search_path = public, auth
as $$
declare r record;
begin
  if auth.uid() is null then return null; end if;
  for r in select hotel_id, count(*) n from old_rows group by hotel_id loop
    perform public.audit('analytics.delete', r.hotel_id, tg_table_name, jsonb_build_object('linhas', r.n));
  end loop;
  return null;
end $$;

do $$
declare t text;
begin
  foreach t in array array['analytics_events', 'analytics_daily', 'analytics_hourly'] loop
    execute format('drop trigger if exists audit_delete on public.%I', t);
    execute format('create trigger audit_delete after delete on public.%I referencing old table as old_rows
                    for each statement execute function public.audit_analytics_delete()', t);
  end loop;
end $$;

-- Reset de 2FA: registrado na própria função (as tabelas de auth são do Supabase).
create or replace function public.platform_reset_2fa(p_user uuid)
returns void
language plpgsql security definer set search_path = public, auth
as $$
begin
  perform public.assert_platform_admin();
  if p_user = auth.uid() then
    raise exception 'Você não pode redefinir a sua própria 2FA por aqui (use o SQL Editor).';
  end if;
  delete from auth.mfa_factors where user_id = p_user;
  delete from auth.sessions where user_id = p_user;
  perform public.audit('user.reset_2fa', null, (select email from auth.users where id = p_user));
end $$;

-- ── Leitura (super admin) ───────────────────────────────────────────
create or replace function public.platform_audit_log(p_hotel text default null, p_limit int default 200)
returns table (seq bigint, ts timestamptz, actor_email text, hotel_id text, action text, target text, details jsonb)
language plpgsql stable security definer set search_path = public
as $$
begin
  perform public.assert_platform_admin();
  return query
  select l.seq, l.ts, l.actor_email, l.hotel_id, l.action, l.target, l.details
  from public.audit_log l
  where p_hotel is null or l.hotel_id = p_hotel
  order by l.seq desc
  limit least(greatest(p_limit, 1), 1000);
end $$;

-- Confere a cadeia inteira. ok = true se nada foi adulterado; senão, broken_at = 1º registro com problema.
create or replace function public.platform_audit_verify()
returns table (ok boolean, total bigint, broken_at bigint)
language plpgsql stable security definer set search_path = public
as $$
declare
  r public.audit_log%rowtype;
  prev text := repeat('0', 64);
  expected bigint := 1;
begin
  perform public.assert_platform_admin();
  for r in select * from public.audit_log order by seq loop
    if r.seq <> expected or r.prev_hash <> prev or r.hash <> public.audit_row_hash(r) then
      return query select false, (select count(*) from public.audit_log), r.seq;
      return;
    end if;
    prev := r.hash;
    expected := expected + 1;
  end loop;
  return query select true, expected - 1, null::bigint;
end $$;

revoke all on function public.platform_audit_log(text, int) from public, anon;
revoke all on function public.platform_audit_verify() from public, anon;
grant execute on function public.platform_audit_log(text, int) to authenticated;
grant execute on function public.platform_audit_verify() to authenticated;

-- Primeiro registro da cadeia (só na primeira vez).
do $$ begin
  if not exists (select 1 from public.audit_log) then perform public.audit('audit.start', null); end if;
end $$;
