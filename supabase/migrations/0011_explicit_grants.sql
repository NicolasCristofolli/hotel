-- ════════════════════════════════════════════════════════════════════
--  Permissões explícitas + reforços apontados pelos testes de segurança (supabase/tests).
--  Rode no SQL Editor DEPOIS de publicar o site novo (o portal passa a usar hotel_public()). Idempotente.
--
--   • Cada tabela diz exatamente o que anon/authenticated podem fazer (antes dependia do padrão do
--     projeto Supabase: num projeto criado com o padrão antigo, um admin de hotel poderia mudar
--     listed/timezone/config_rev e um visitante poderia escolher a data dos cliques).
--   • Visitantes não listam mais todos os hotéis pela API (/rest/v1/hotels) — nem os que estão fora da
--     vitrine. O portal lê um hotel por vez com hotel_public(id).
--   • Logados (admins) não leem mais hotels.updated_by de outros hotéis.
--   • hotels.timezone precisa ser um fuso válido (um fuso inválido quebrava o /painel e os relatórios).
--   • hotels.config limitado a 512 KB (hoje o maior tem ~22 KB; fotos ficam no Storage, não aqui).
-- ════════════════════════════════════════════════════════════════════

create or replace function public.app_schema_version()
returns int language sql immutable as $$ select 11 $$;
grant execute on function public.app_schema_version() to anon, authenticated;

-- ── Tabelas: zera e concede só o necessário ─────────────────────────
revoke all on public.hotels, public.hotel_admins, public.platform_admins, public.analytics_events,
              public.analytics_daily, public.analytics_hourly, public.hotel_config_versions, public.analytics_rate
  from anon, authenticated;

-- hotels: visitantes não leem a tabela (só hotel_public / public_hotels); admins leem o conteúdo e editam nome/config.
grant select (id, name, config, config_rev, updated_at, created_at, listed, timezone) on public.hotels to authenticated;
grant update (name, config) on public.hotels to authenticated;

grant select on public.hotel_admins, public.platform_admins to authenticated;

grant insert (hotel_id, type, target, label, sid) on public.analytics_events to anon, authenticated;
grant select, delete on public.analytics_events, public.analytics_daily, public.analytics_hourly to authenticated;

-- ── Um hotel por vez, para o portal (substitui GET /rest/v1/hotels?id=eq.X) ──
create or replace function public.hotel_public(p_id text)
returns table (name text, config jsonb, config_rev bigint)
language sql stable security definer set search_path = public
as $$ select h.name, h.config, h.config_rev from public.hotels h where h.id = p_id $$;
revoke all on function public.hotel_public(text) from public;
grant execute on function public.hotel_public(text) to anon, authenticated;

-- ── Fuso válido ─────────────────────────────────────────────────────
create or replace function public.is_valid_timezone(tz text)
returns boolean
language plpgsql immutable
as $$
begin
  perform now() at time zone tz;
  return true;
exception when others then
  return false;
end $$;

alter table public.hotels drop constraint if exists hotels_timezone_valid;
alter table public.hotels add constraint hotels_timezone_valid check (public.is_valid_timezone(timezone));

-- ── Tamanho máximo da config ────────────────────────────────────────
alter table public.hotels drop constraint if exists hotels_config_size;
alter table public.hotels add constraint hotels_config_size check (config is null or octet_length(config::text) <= 524288);

-- ── Cliques: a regra de "hotel existe" não pode depender de o visitante ler a tabela hotels ──
create or replace function public.hotel_exists(hid text)
returns boolean
language sql stable security definer set search_path = public
as $$ select exists (select 1 from public.hotels where id = hid) $$;
revoke all on function public.hotel_exists(text) from public;
grant execute on function public.hotel_exists(text) to anon, authenticated;

drop policy if exists "analytics: hóspede registra" on public.analytics_events;
create policy "analytics: hóspede registra" on public.analytics_events
  for insert to anon, authenticated
  with check (public.hotel_exists(hotel_id));
