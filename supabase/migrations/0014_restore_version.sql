-- ════════════════════════════════════════════════════════════════════
--  Restaurar versão sem perder o estado atual. Rode no SQL Editor depois do 0013. Idempotente.
--
--  Antes, restaurar pelo painel era um "salvar" comum: se a mesma pessoa tinha editado nos últimos
--  15 min, a restauração SOBRESCREVIA a versão atual no histórico — o estado de antes se perdia
--  (apesar de o aviso dizer que ficava guardado). Agora a restauração é feita pelo banco, sempre abre
--  uma versão nova e entra no registro de alterações (hotel.restore).
-- ════════════════════════════════════════════════════════════════════

create or replace function public.app_schema_version()
returns int language sql immutable as $$ select 14 $$;
grant execute on function public.app_schema_version() to anon, authenticated;

create or replace function public.hotels_config_history()
returns trigger
language plpgsql security definer set search_path = public, auth
as $$
declare
  uid uuid := auth.uid();
  last public.hotel_config_versions%rowtype;
  fresh boolean := coalesce(current_setting('app.new_version', true), '') = '1';
begin
  if new.config is not distinct from old.config then
    return new;
  end if;
  new.config_rev := old.config_rev + 1;
  if new.config is null then
    return new;
  end if;

  select * into last from public.hotel_config_versions where hotel_id = new.id order by id desc limit 1;
  if not fresh and last.id is not null and uid is not null and last.saved_by = uid
     and last.saved_at > now() - interval '15 minutes' then
    update public.hotel_config_versions
      set config = new.config, saved_at = now(), edits = edits + 1
      where id = last.id;
  else
    insert into public.hotel_config_versions (hotel_id, config, saved_by, saved_by_email)
    values (new.id, new.config, uid, (select email from auth.users where id = uid));
    delete from public.hotel_config_versions v
      where v.hotel_id = new.id
        and v.id < (select min(id) from (select id from public.hotel_config_versions
                                         where hotel_id = new.id order by id desc limit 100) keep);
  end if;
  return new;
end $$;

create or replace function public.hotel_restore_version(p_id bigint)
returns jsonb
language plpgsql security definer set search_path = public
as $$
declare
  hid text;
  cfg jsonb;
  saved timestamptz;
  rev bigint;
begin
  select v.hotel_id, v.config, v.saved_at into hid, cfg, saved from public.hotel_config_versions v where v.id = p_id;
  if hid is null or not public.is_hotel_admin(hid, array['owner','admin']) then
    raise exception 'Acesso negado.' using errcode = '42501';
  end if;
  perform set_config('app.new_version', '1', true);
  update public.hotels set config = cfg where id = hid returning config_rev into rev;
  perform set_config('app.new_version', '', true);
  perform public.audit('hotel.restore', hid, null, jsonb_build_object('versao', p_id, 'de', saved));
  return jsonb_build_object('config', cfg, 'config_rev', rev);
end $$;
revoke all on function public.hotel_restore_version(bigint) from public, anon;
grant execute on function public.hotel_restore_version(bigint) to authenticated;
