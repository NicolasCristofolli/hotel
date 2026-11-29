-- ════════════════════════════════════════════════════════════════════
--  Monitoramento: registro de erros do site + status de saúde. Rode no SQL Editor depois do 0011
--  (e depois de publicar o site novo). Idempotente.
--
--   • client_errors — erros de JavaScript que acontecem no celular dos hóspedes e no painel. O site
--     envia sozinho; o super admin vê no /painel (card "Erros do site"). Guardados por 30 dias.
--     Limite contra spam: 30 por hora por IP e 2.000 por hora no total — o excesso é descartado.
--   • health() — resumo público para o monitor automático (.github/workflows/monitor.yml): versão do
--     banco, erros na última hora e espaço usado. Só números agregados, nada de conteúdo.
-- ════════════════════════════════════════════════════════════════════

create or replace function public.app_schema_version()
returns int language sql immutable as $$ select 12 $$;
grant execute on function public.app_schema_version() to anon, authenticated;

-- ── Erros ───────────────────────────────────────────────────────────
create table if not exists public.client_errors (
  id        bigint generated always as identity primary key,
  ts        timestamptz not null default now(),
  hotel_id  text check (char_length(hotel_id) <= 40),           -- null = página da plataforma
  area      text not null check (area in ('guest', 'admin', 'platform')),
  message   text not null check (char_length(message) <= 500),
  stack     text check (char_length(stack) <= 4000),
  url       text check (char_length(url) <= 300),
  release   text check (char_length(release) <= 40),            -- versão do site (build)
  ua        text check (char_length(ua) <= 300)
);
create index if not exists client_errors_ts on public.client_errors (ts desc);
alter table public.client_errors enable row level security;
revoke all on public.client_errors from anon, authenticated;
grant insert (hotel_id, area, message, stack, url, release, ua) on public.client_errors to anon, authenticated;

drop policy if exists "client_errors: site registra" on public.client_errors;
create policy "client_errors: site registra" on public.client_errors
  for insert to anon, authenticated with check (true);

create or replace function public.client_errors_guard()
returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  headers json := nullif(current_setting('request.headers', true), '')::json;
  ip text;
  hr timestamptz := date_trunc('hour', now());
  used int;
begin
  if headers is null then
    return new;
  end if;
  ip := coalesce(headers ->> 'cf-connecting-ip', split_part(headers ->> 'x-forwarded-for', ',', 1), '');
  insert into public.analytics_rate as r (bucket, hour, n) values ('err:' || md5(trim(ip)), hr, 1)
  on conflict (bucket, hour) do update set n = r.n + 1 returning r.n into used;
  if used > 30 then return null; end if;
  insert into public.analytics_rate as r (bucket, hour, n) values ('err:*', hr, 1)
  on conflict (bucket, hour) do update set n = r.n + 1 returning r.n into used;
  if used > 2000 then return null; end if;
  return new;
end $$;

drop trigger if exists client_errors_guard on public.client_errors;
create trigger client_errors_guard before insert on public.client_errors
  for each row execute function public.client_errors_guard();

-- Super admin: erros agrupados (mesma mensagem = uma linha), mais recentes primeiro.
create or replace function public.platform_errors(p_days int default 7)
returns table (message text, area text, hotels text[], n bigint, first_ts timestamptz, last_ts timestamptz,
               stack text, url text, release text, ua text)
language plpgsql stable security definer set search_path = public
as $$
begin
  perform public.assert_platform_admin();
  return query
  select e.message, e.area,
         array_remove(array_agg(distinct e.hotel_id), null),
         count(*), min(e.ts), max(e.ts),
         (array_agg(e.stack order by e.ts desc))[1],
         (array_agg(e.url order by e.ts desc))[1],
         (array_agg(e.release order by e.ts desc))[1],
         (array_agg(e.ua order by e.ts desc))[1]
  from public.client_errors e
  where e.ts > now() - make_interval(days => p_days)
  group by e.message, e.area
  order by max(e.ts) desc
  limit 100;
end $$;

create or replace function public.platform_clear_errors()
returns void
language plpgsql security definer set search_path = public
as $$
begin
  perform public.assert_platform_admin();
  delete from public.client_errors where true;
end $$;

revoke all on function public.platform_errors(int) from public, anon;
revoke all on function public.platform_clear_errors() from public, anon;
grant execute on function public.platform_errors(int) to authenticated;
grant execute on function public.platform_clear_errors() to authenticated;

-- ── Saúde (para o monitor automático) ───────────────────────────────
create or replace function public.health()
returns jsonb
language sql stable security definer set search_path = public, storage
as $$
  select jsonb_build_object(
    'schema', public.app_schema_version(),
    'errors_1h', (select count(*) from public.client_errors where ts > now() - interval '1 hour'),
    'db_mb', round(pg_database_size(current_database()) / 1048576.0),
    'storage_mb', round(coalesce((select sum((metadata ->> 'size')::bigint) from storage.objects), 0) / 1048576.0)
  )
$$;
revoke all on function public.health() from public;
grant execute on function public.health() to anon, authenticated;

-- ── Limpeza diária (pg_cron do 0007): erros com mais de 30 dias ────
create or replace function public.purge_old_analytics(keep_days int default 90)
returns bigint
language plpgsql security definer set search_path = public
as $$
declare deleted bigint;
begin
  delete from public.analytics_events e
  using public.hotels h
  where h.id = e.hotel_id and e.ts < public.analytics_retention_start(h.timezone, keep_days);
  get diagnostics deleted = row_count;
  delete from public.analytics_rate where hour < now() - interval '1 day';
  delete from public.client_errors where ts < now() - interval '30 days';
  return deleted;
end $$;
revoke all on function public.purge_old_analytics(int) from public, anon, authenticated;
