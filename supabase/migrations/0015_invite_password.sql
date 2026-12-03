-- ════════════════════════════════════════════════════════════════════
--  Convite de admin: saber se a pessoa JÁ CRIOU uma senha. Rode no SQL Editor depois do 0014. Idempotente.
--
--  Antes, a Edge Function de convite decidia "já usa o sistema" por `last_sign_in_at`. Só que abrir o
--  link de convite já conta como login — inclusive quando quem "abre" é a prévia do WhatsApp/e-mail.
--  Resultado: a pessoa ficava marcada como ativa SEM senha, e um novo convite só "vinculava" sem link,
--  sem nenhum jeito de criar a senha. Agora a função também devolve has_password.
-- ════════════════════════════════════════════════════════════════════

create or replace function public.app_schema_version()
returns int language sql immutable as $$ select 15 $$;
grant execute on function public.app_schema_version() to anon, authenticated;

-- O tipo de retorno muda → precisa recriar.
drop function if exists public.platform_find_user(text);
create function public.platform_find_user(p_email text)
returns table (user_id uuid, signed_in boolean, has_password boolean)
language plpgsql stable security definer set search_path = public, auth
as $$
begin
  perform public.assert_platform_admin();
  return query
  select u.id, u.last_sign_in_at is not null, coalesce(u.encrypted_password, '') <> ''
  from auth.users u
  where lower(u.email) = lower(trim(p_email))
  limit 1;
end $$;

revoke all on function public.platform_find_user(text) from public, anon;
grant execute on function public.platform_find_user(text) to authenticated;
