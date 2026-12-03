-- ════════════════════════════════════════════════════════════════════
--  Testes de segurança do banco (RLS, permissões, 2FA, isolamento entre hotéis).
--  NÃO rode no projeto de produção: roda num Postgres local descartável — veja supabase/tests/run.sh.
--  Cada linha do resultado é PASS/FAIL; o script termina com erro se algum FAIL.
-- ════════════════════════════════════════════════════════════════════
\set ON_ERROR_STOP 1
\set QUIET 1

create schema if not exists test;
create table if not exists test.results (n serial, ok boolean, label text);
truncate test.results;
\o /dev/null
grant usage on schema test to anon, authenticated;
grant insert on test.results to anon, authenticated;
grant usage on sequence test.results_n_seq to anon, authenticated;

create or replace function test.check(ok boolean, label text) returns void language sql as $$
  insert into test.results (ok, label) values (coalesce(ok, false), label) $$;
grant execute on function test.check(boolean, text) to anon, authenticated;

-- Leitura que deve voltar vazia OU ser recusada por falta de permissão.
create or replace function test.sees_nothing(q text, label text) returns void language plpgsql as $$
declare n bigint;
begin
  execute format('select count(*) from (%s) q', q) into n;
  perform test.check(n = 0, label);
exception when insufficient_privilege then perform test.check(true, label);
end $$;
grant execute on function test.sees_nothing(text, text) to anon, authenticated;

-- ── Fixtures ────────────────────────────────────────────────────────
-- Usuários: A1 owner do hotel A · A2 admin de A · A3 staff de A · B1 owner do hotel B
--           P  admin da plataforma · X  logado sem vínculo nenhum
--           M  admin de 2 hotéis com papéis diferentes: admin do oculto + staff do B
--           N  convidado que abriu o link (last_sign_in_at) mas NUNCA criou senha
insert into auth.users (id, email, last_sign_in_at) values
  ('00000000-0000-0000-0000-0000000000a1', 'a1@t', now()),
  ('00000000-0000-0000-0000-0000000000a2', 'a2@t', now()),
  ('00000000-0000-0000-0000-0000000000a3', 'a3@t', now()),
  ('00000000-0000-0000-0000-0000000000b1', 'b1@t', now()),
  ('00000000-0000-0000-0000-0000000000ff', 'p@t',  now()),
  ('00000000-0000-0000-0000-0000000000cc', 'x@t',  now()),
  ('00000000-0000-0000-0000-0000000000dd', 'm@t',  now())
on conflict do nothing;
update auth.users set encrypted_password = '$2a$10$hash' where encrypted_password is null;
insert into auth.users (id, email, last_sign_in_at, encrypted_password) values
  ('00000000-0000-0000-0000-0000000000ee', 'n@t', now(), '')
on conflict do nothing;
insert into auth.mfa_factors (user_id, status) select id, 'verified' from auth.users;

insert into public.hotels (id, name, config) values
  ('hotel-a', 'Hotel A', '{"identity":{"name":"A"}}'),
  ('hotel-b', 'Hotel B', '{"identity":{"name":"B"},"wifi":{"password":"segredo-b"}}'),
  ('hotel-oculto', 'Oculto', '{"identity":{"name":"Oculto"}}')
on conflict (id) do nothing;
update public.hotels set listed = false where id = 'hotel-oculto';
insert into public.hotel_admins (hotel_id, user_id, role) values
  ('hotel-a', '00000000-0000-0000-0000-0000000000a1', 'owner'),
  ('hotel-a', '00000000-0000-0000-0000-0000000000a2', 'admin'),
  ('hotel-a', '00000000-0000-0000-0000-0000000000a3', 'staff'),
  ('hotel-b', '00000000-0000-0000-0000-0000000000b1', 'owner'),
  ('hotel-oculto', '00000000-0000-0000-0000-0000000000dd', 'admin'),
  ('hotel-b', '00000000-0000-0000-0000-0000000000dd', 'staff')
on conflict do nothing;
insert into public.platform_admins (user_id) values ('00000000-0000-0000-0000-0000000000ff') on conflict do nothing;
insert into public.analytics_events (hotel_id, type, target, label, sid) values
  ('hotel-a', 'session', 'home', 'Home', 's1'), ('hotel-a', 'page', 'home', 'Home', 's1'),
  ('hotel-b', 'session', 'home', 'Home', 's2'), ('hotel-b', 'wifi', 'wifi', 'Wi-Fi', 's2');
update public.hotels set config = config || '{"v":1}' where id in ('hotel-a', 'hotel-b');
insert into storage.buckets (id, name, public) values ('hotel-assets', 'hotel-assets', true) on conflict do nothing;
insert into storage.objects (bucket_id, name) values ('hotel-assets', 'hotel-b/logo.png');

-- ── Catálogo: toda tabela exposta tem RLS; toda função SECURITY DEFINER fixa search_path ──
select test.check(not exists (
  select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity), 'catálogo: RLS ligado em todas as tabelas de public');
select test.check(not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.prosecdef
    and not exists (select 1 from unnest(p.proconfig) c where c like 'search_path=%')),
  'catálogo: toda função SECURITY DEFINER tem search_path fixo');
select test.check(not exists (
  select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and (p.proname like 'platform\_%' or p.proname in ('purge_old_analytics'))
    and has_function_privilege('anon', p.oid, 'execute')),
  'catálogo: anon não executa funções platform_* / purge');

-- ════════════════ VISITANTE ANÔNIMO (hóspede / internet) ════════════════
set role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', false);

select test.check((select config ->> 'v' from public.hotel_public('hotel-a')) = '1', 'anon: lê a config de um hotel (hotel_public)');
select test.check((select count(*) from public.hotel_public('hotel-oculto')) = 1, 'anon: hotel fora da vitrine continua acessível pelo endereço');
do $$ begin perform updated_by from public.hotels limit 1; perform test.check(false, 'anon: NÃO lê hotels.updated_by');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO lê hotels.updated_by'); end $$;
do $$ begin perform 1 from public.hotels; perform test.check(false, 'anon: NÃO lista todos os hotéis em /rest/v1/hotels');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO lista todos os hotéis em /rest/v1/hotels'); end $$;
select test.check(not exists (select 1 from public.public_hotels() where id = 'hotel-oculto'), 'anon: vitrine esconde hotel não listado');

do $$ declare n int; begin
  update public.hotels set name = 'hack' where id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 0, 'anon: NÃO altera hotels');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO altera hotels'); end $$;
do $$ begin insert into public.hotels (id, name) values ('hack-anon', 'x'); perform test.check(false, 'anon: NÃO cria hotel');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO cria hotel'); end $$;
do $$ declare n int; begin delete from public.hotels; get diagnostics n = row_count; perform test.check(n = 0, 'anon: NÃO apaga hotels');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO apaga hotels'); end $$;

select test.sees_nothing('select 1 from public.hotel_admins', 'anon: NÃO vê hotel_admins');
select test.sees_nothing('select 1 from public.platform_admins', 'anon: NÃO vê platform_admins');
select test.sees_nothing('select 1 from public.analytics_events', 'anon: NÃO lê analytics_events');
select test.sees_nothing('select 1 from public.analytics_daily', 'anon: NÃO lê analytics_daily');
do $$ begin perform 1 from public.hotel_config_versions; perform test.check(false, 'anon: NÃO lê histórico de versões');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO lê histórico de versões'); end $$;
do $$ begin perform 1 from public.analytics_rate; perform test.check(false, 'anon: NÃO lê analytics_rate');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO lê analytics_rate'); end $$;
do $$ declare n int; begin
  insert into public.hotel_admins (hotel_id, user_id, role) values ('hotel-a', '00000000-0000-0000-0000-0000000000cc', 'owner');
  perform test.check(false, 'anon: NÃO se cadastra como admin');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO se cadastra como admin'); end $$;

insert into public.analytics_events (hotel_id, type, target, label, sid) values ('hotel-a', 'shortcut', 'x', 'X', 'anon1');
select test.check(true, 'anon: registra clique (analytics)');
do $$ begin insert into public.analytics_events (hotel_id, type, target, label, sid) values ('nao-existe', 'page', 'x', 'x', 's');
  perform test.check(false, 'anon: clique em hotel inexistente é recusado');
exception when others then perform test.check(true, 'anon: clique em hotel inexistente é recusado'); end $$;
do $$ begin insert into public.analytics_events (hotel_id, type, target, label, sid) values ('hotel-a', 'hack', 'x', 'x', 's');
  perform test.check(false, 'anon: tipo de evento inválido é recusado');
exception when others then perform test.check(true, 'anon: tipo de evento inválido é recusado'); end $$;
do $$ begin insert into public.analytics_events (hotel_id, type, target, label, sid) values ('hotel-a', 'page', repeat('x', 500), 'x', 's');
  perform test.check(false, 'anon: target > 80 chars é recusado');
exception when others then perform test.check(true, 'anon: target > 80 chars é recusado'); end $$;
do $$ begin insert into public.analytics_events (hotel_id, type, target, label, sid, ts) values ('hotel-a', 'page', 'x', 'x', 's', '2020-01-01');
  perform test.check(false, 'anon: NÃO escolhe a data (ts) do clique');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO escolhe a data (ts) do clique'); end $$;

do $$ begin perform public.platform_hotels(); perform test.check(false, 'anon: NÃO chama platform_hotels()');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO chama platform_hotels()'); end $$;
do $$ begin perform public.hotel_report('hotel-a', 7); perform test.check(false, 'anon: NÃO chama hotel_report()');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO chama hotel_report()'); end $$;
do $$ begin perform public.purge_old_analytics(0); perform test.check(false, 'anon: NÃO chama purge_old_analytics()');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO chama purge_old_analytics()'); end $$;

select test.sees_nothing('select 1 from public.audit_log', 'auditoria: anon NÃO lê o log');
-- Storage como anônimo
do $$ begin insert into storage.objects (bucket_id, name) values ('hotel-assets', 'hotel-a/hack.png');
  perform test.check(false, 'anon: NÃO envia arquivo');
exception when insufficient_privilege then perform test.check(true, 'anon: NÃO envia arquivo'); end $$;
select test.sees_nothing('select 1 from storage.objects', 'anon: NÃO lista arquivos pela API');
reset role;

-- Limite de cliques: 601 eventos com o mesmo sid → só 600 entram
select set_config('request.headers', '{"cf-connecting-ip":"1.2.3.4"}', false);
set role anon;
insert into public.analytics_events (hotel_id, type, target, label, sid)
select 'hotel-a', 'page', 'flood', 'flood', 'flood-sid' from generate_series(1, 601);
reset role;
select test.check((select count(*) from public.analytics_events where sid = 'flood-sid') = 600, 'rate limit: 601º clique da mesma sessão descartado');
select set_config('request.headers', '', false);

-- Registro de erros (0012): anon grava, mas não lê; spam limitado
set role anon;
insert into public.client_errors (hotel_id, area, message) values ('hotel-a', 'guest', 'TypeError: x');
select test.check(true, 'erros: site (anon) registra erro');
select test.sees_nothing('select 1 from public.client_errors', 'erros: anon NÃO lê os erros');
do $$ begin perform public.platform_errors(7); perform test.check(false, 'erros: anon NÃO chama platform_errors()');
exception when insufficient_privilege then perform test.check(true, 'erros: anon NÃO chama platform_errors()'); end $$;
do $$ begin perform public.platform_clear_errors(); perform test.check(false, 'erros: anon NÃO apaga erros');
exception when insufficient_privilege then perform test.check(true, 'erros: anon NÃO apaga erros'); end $$;
do $$ begin insert into public.client_errors (area, message) values ('guest', repeat('x', 600));
  perform test.check(false, 'erros: mensagem > 500 chars é recusada');
exception when others then perform test.check(true, 'erros: mensagem > 500 chars é recusada'); end $$;
select test.check((public.health() ->> 'schema')::int = public.app_schema_version(), 'saúde: health() responde para o monitor');
reset role;
select set_config('request.headers', '{"cf-connecting-ip":"9.9.9.9"}', false);
set role anon;
insert into public.client_errors (area, message) select 'guest', 'spam ' || g from generate_series(1, 40) g;
reset role;
select test.check((select count(*) from public.client_errors where message like 'spam %') = 30, 'erros: 31º erro do mesmo IP na hora é descartado');
select set_config('request.headers', '', false);

-- ════════════════ USUÁRIO LOGADO SEM 2FA (aal1) ════════════════
set role authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000a1","aal":"aal1"}', false);
do $$ declare n int; begin update public.hotels set name = 'sem2fa' where id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 0, 'aal1: owner SEM 2FA não edita o próprio hotel'); end $$;
select test.check((select count(*) from public.analytics_events) = 0, 'aal1: owner SEM 2FA não lê analytics');
do $$ begin perform public.hotel_report('hotel-a', 7); perform test.check(false, 'aal1: owner SEM 2FA não gera relatório');
exception when insufficient_privilege then perform test.check(true, 'aal1: owner SEM 2FA não gera relatório'); end $$;
do $$ begin insert into storage.objects (bucket_id, name) values ('hotel-assets', 'hotel-a/sem2fa.png');
  perform test.check(false, 'aal1: owner SEM 2FA não envia arquivo');
exception when insufficient_privilege then perform test.check(true, 'aal1: owner SEM 2FA não envia arquivo'); end $$;

select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000ff","aal":"aal1"}', false);
do $$ begin perform public.platform_hotels(); perform test.check(false, 'aal1: super admin SEM 2FA não usa /painel');
exception when insufficient_privilege then perform test.check(true, 'aal1: super admin SEM 2FA não usa /painel'); end $$;

-- ════════════════ ISOLAMENTO: owner do hotel A (aal2) ════════════════
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000a1","aal":"aal2"}', false);
select test.check((select bool_and(hotel_id = 'hotel-a') and count(*) > 0 from public.analytics_events), 'isolamento: A só lê analytics do hotel A');
select test.check((select coalesce(bool_and(hotel_id = 'hotel-a'), true) from public.analytics_daily), 'isolamento: A só lê analytics_daily de A');
select test.check((select coalesce(bool_and(hotel_id = 'hotel-a'), true) from public.analytics_hourly), 'isolamento: A só lê analytics_hourly de A');
select test.check((select bool_and(hotel_id = 'hotel-a') from public.hotel_admins), 'isolamento: A só vê vínculos de admin próprios');
do $$ declare n int; begin update public.hotels set config = '{"hack":1}' where id = 'hotel-b'; get diagnostics n = row_count;
  perform test.check(n = 0, 'isolamento: A NÃO edita o hotel B'); end $$;
do $$ declare n int; begin delete from public.analytics_events where hotel_id = 'hotel-b'; get diagnostics n = row_count;
  perform test.check(n = 0, 'isolamento: A NÃO apaga analytics do hotel B'); end $$;
do $$ declare n int; begin delete from public.analytics_daily where hotel_id = 'hotel-b'; get diagnostics n = row_count;
  perform test.check(n = 0, 'isolamento: A NÃO apaga resumos do hotel B'); end $$;
do $$ begin perform public.hotel_report('hotel-b', 7); perform test.check(false, 'isolamento: A NÃO gera relatório do hotel B');
exception when insufficient_privilege then perform test.check(true, 'isolamento: A NÃO gera relatório do hotel B'); end $$;
do $$ begin perform public.hotel_versions('hotel-b'); perform test.check(false, 'isolamento: A NÃO lista versões do hotel B');
exception when insufficient_privilege then perform test.check(true, 'isolamento: A NÃO lista versões do hotel B'); end $$;
do $$ declare vid bigint; begin
  reset role; select id into vid from public.hotel_config_versions where hotel_id = 'hotel-b' limit 1; set role authenticated;
  perform public.hotel_version_config(vid); perform test.check(false, 'isolamento: A NÃO lê versão (por id) do hotel B');
exception when insufficient_privilege then perform test.check(true, 'isolamento: A NÃO lê versão (por id) do hotel B'); end $$;
do $$ begin insert into storage.objects (bucket_id, name) values ('hotel-assets', 'hotel-b/hack.png');
  perform test.check(false, 'isolamento: A NÃO envia arquivo na pasta do hotel B');
exception when insufficient_privilege then perform test.check(true, 'isolamento: A NÃO envia arquivo na pasta do hotel B'); end $$;
do $$ declare n int; begin update storage.objects set name = 'hotel-b/logo.png' where name = 'hotel-b/logo.png'; get diagnostics n = row_count;
  perform test.check(n = 0, 'isolamento: A NÃO sobrescreve arquivo do hotel B'); end $$;
do $$ declare n int; begin delete from storage.objects where name like 'hotel-b/%'; get diagnostics n = row_count;
  perform test.check(n = 0, 'isolamento: A NÃO apaga arquivo do hotel B'); end $$;
insert into storage.objects (bucket_id, name) values ('hotel-assets', 'hotel-a/logo.png');
select test.check(true, 'isolamento: A envia arquivo na própria pasta');
do $$ begin insert into storage.objects (bucket_id, name) values ('hotel-assets', 'raiz.png');
  perform test.check(false, 'storage: arquivo fora de pasta de hotel é recusado');
exception when others then perform test.check(true, 'storage: arquivo fora de pasta de hotel é recusado'); end $$;
do $$ begin insert into storage.objects (bucket_id, name) values ('outro-bucket', 'hotel-a/x.png');
  perform test.check(false, 'storage: outro bucket é recusado');
exception when others then perform test.check(true, 'storage: outro bucket é recusado'); end $$;

-- ════════════════ PERMISSÕES ADMINISTRATIVAS ════════════════
-- Owner A não escala privilégio
do $$ begin insert into public.hotel_admins (hotel_id, user_id, role) values ('hotel-b', '00000000-0000-0000-0000-0000000000a1', 'owner');
  perform test.check(false, 'permissões: A NÃO se adiciona como admin do hotel B');
exception when insufficient_privilege then perform test.check(true, 'permissões: A NÃO se adiciona como admin do hotel B'); end $$;
do $$ declare n int; begin update public.hotel_admins set hotel_id = 'hotel-b' where user_id = auth.uid(); get diagnostics n = row_count;
  perform test.check(n = 0, 'permissões: A NÃO muda o próprio vínculo para o hotel B');
exception when insufficient_privilege then perform test.check(true, 'permissões: A NÃO muda o próprio vínculo para o hotel B'); end $$;
do $$ begin insert into public.platform_admins (user_id) values (auth.uid());
  perform test.check(false, 'permissões: A NÃO vira admin da plataforma');
exception when insufficient_privilege then perform test.check(true, 'permissões: A NÃO vira admin da plataforma'); end $$;
do $$ begin perform public.platform_set_admin('hotel-b', auth.uid(), 'owner'); perform test.check(false, 'permissões: A NÃO usa platform_set_admin');
exception when insufficient_privilege then perform test.check(true, 'permissões: A NÃO usa platform_set_admin'); end $$;
do $$ begin perform public.platform_reset_2fa('00000000-0000-0000-0000-0000000000b1'); perform test.check(false, 'permissões: A NÃO reseta 2FA de outro');
exception when insufficient_privilege then perform test.check(true, 'permissões: A NÃO reseta 2FA de outro'); end $$;
-- Owner A só pode mexer em nome/config do próprio hotel — não nas colunas de controle da plataforma
do $$ declare n int; begin update public.hotels set listed = false where id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 0, 'permissões: A NÃO muda hotels.listed (vitrine é do super admin)');
exception when insufficient_privilege then perform test.check(true, 'permissões: A NÃO muda hotels.listed (vitrine é do super admin)'); end $$;
do $$ declare n int; begin update public.hotels set timezone = 'Fuso/Invalido' where id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 0, 'permissões: A NÃO muda hotels.timezone');
exception when insufficient_privilege then perform test.check(true, 'permissões: A NÃO muda hotels.timezone'); end $$;
do $$ declare n int; begin update public.hotels set config_rev = 0, created_at = '2000-01-01' where id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 0, 'permissões: A NÃO muda config_rev/created_at');
exception when insufficient_privilege then perform test.check(true, 'permissões: A NÃO muda config_rev/created_at'); end $$;
do $$ declare n int; begin update public.hotels set config = config || '{"x":1}' where id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 1, 'permissões: A edita o conteúdo do próprio hotel'); end $$;
-- Log de alterações (0013): a edição de A ficou registrada, mas A não lê nem apaga o log
do $$ declare ok boolean; begin
  reset role; select exists (select 1 from public.audit_log where action = 'hotel.config' and hotel_id = 'hotel-a'
                             and actor = '00000000-0000-0000-0000-0000000000a1' and actor_email = 'a1@t') into ok;
  set role authenticated; perform test.check(ok, 'auditoria: edição do conteúdo fica registrada com quem fez'); end $$;
select test.sees_nothing('select 1 from public.audit_log', 'auditoria: admin de hotel NÃO lê o log direto');
do $$ begin perform public.platform_audit_log(); perform test.check(false, 'auditoria: admin de hotel NÃO usa platform_audit_log');
exception when insufficient_privilege then perform test.check(true, 'auditoria: admin de hotel NÃO usa platform_audit_log'); end $$;
do $$ declare n int; begin delete from public.audit_log; get diagnostics n = row_count;
  perform test.check(n = 0, 'auditoria: admin de hotel NÃO apaga o log');
exception when insufficient_privilege then perform test.check(true, 'auditoria: admin de hotel NÃO apaga o log'); end $$;
do $$ begin insert into public.audit_log (seq, action, prev_hash, hash) values (999, 'falso', '', '');
  perform test.check(false, 'auditoria: admin de hotel NÃO insere registro falso');
exception when insufficient_privilege then perform test.check(true, 'auditoria: admin de hotel NÃO insere registro falso'); end $$;
-- Restaurar versão (0014): sempre cria versão nova — o estado de antes (editado há segundos) fica no histórico
do $$ declare before_n int; after_n int; cur jsonb; first_id bigint; kept boolean; begin
  reset role;
  select count(*), min(id) into before_n, first_id from public.hotel_config_versions where hotel_id = 'hotel-a';
  select config into cur from public.hotels where id = 'hotel-a';
  set role authenticated;
  perform public.hotel_restore_version(first_id);
  reset role;
  select count(*) into after_n from public.hotel_config_versions where hotel_id = 'hotel-a';
  select exists (select 1 from public.hotel_config_versions where hotel_id = 'hotel-a' and config = cur) into kept;
  set role authenticated;
  perform test.check(after_n = before_n + 1 and kept, 'versões: restaurar cria versão nova e guarda o estado anterior');
end $$;
do $$ declare vid bigint; begin
  reset role; select id into vid from public.hotel_config_versions where hotel_id = 'hotel-b' limit 1; set role authenticated;
  perform public.hotel_restore_version(vid); perform test.check(false, 'isolamento: A NÃO restaura versão do hotel B');
exception when insufficient_privilege then perform test.check(true, 'isolamento: A NÃO restaura versão do hotel B'); end $$;
do $$ begin update public.hotels set config = jsonb_build_object('big', repeat('x', 6000000)) where id = 'hotel-a';
  perform test.check(false, 'permissões: config gigante (6 MB) é recusada');
exception when others then perform test.check(true, 'permissões: config gigante (6 MB) é recusada'); end $$;

-- Staff só vê relatórios
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000a3","aal":"aal2"}', false);
do $$ declare n int; begin update public.hotels set name = 'staff' where id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 0, 'staff: NÃO edita o hotel'); end $$;
do $$ declare n int; begin delete from public.analytics_events where hotel_id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 0, 'staff: NÃO apaga analytics'); end $$;
do $$ begin perform public.hotel_report('hotel-a', 7); perform test.check(true, 'staff: gera relatório do próprio hotel');
exception when others then perform test.check(false, 'staff: gera relatório do próprio hotel'); end $$;
do $$ begin perform public.hotel_versions('hotel-a'); perform test.check(false, 'staff: NÃO vê histórico de versões');
exception when insufficient_privilege then perform test.check(true, 'staff: NÃO vê histórico de versões'); end $$;
do $$ begin insert into storage.objects (bucket_id, name) values ('hotel-assets', 'hotel-a/staff.png');
  perform test.check(false, 'staff: NÃO envia arquivo');
exception when insufficient_privilege then perform test.check(true, 'staff: NÃO envia arquivo'); end $$;

-- Logado sem vínculo nenhum (ex.: se o cadastro público estiver aberto no Supabase)
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000cc","aal":"aal2"}', false);
select test.check((select count(*) from public.analytics_events) = 0, 'sem vínculo: NÃO lê analytics de ninguém');
select test.check((select count(*) from public.hotel_admins) = 0, 'sem vínculo: NÃO vê admins');
do $$ declare n int; begin update public.hotels set name = 'x'; get diagnostics n = row_count;
  perform test.check(n = 0, 'sem vínculo: NÃO edita hotel nenhum'); end $$;
do $$ begin perform public.platform_errors(7); perform test.check(false, 'sem vínculo: NÃO lê erros do site');
exception when insufficient_privilege then perform test.check(true, 'sem vínculo: NÃO lê erros do site'); end $$;
do $$ begin perform public.platform_hotels(); perform test.check(false, 'sem vínculo: NÃO usa /painel');
exception when insufficient_privilege then perform test.check(true, 'sem vínculo: NÃO usa /painel'); end $$;
do $$ begin perform updated_by from public.hotels limit 1; perform test.check(false, 'sem vínculo: NÃO lê hotels.updated_by');
exception when insufficient_privilege then perform test.check(true, 'sem vínculo: NÃO lê hotels.updated_by'); end $$;

-- Owner de hotel NÃO é admin da plataforma: nenhuma função do /painel funciona para ele
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000a1","aal":"aal2"}', false);
select test.check(public.is_platform_admin() = false, 'painel: owner de hotel NÃO é admin da plataforma');
select test.check(public.is_hotel_admin('hotel-b') = false, 'isolamento: owner de A NÃO conta como admin de B');
select test.sees_nothing('select 1 from public.platform_admins', 'painel: owner de hotel NÃO vê a lista de admins da plataforma');
do $$ begin perform public.platform_hotel_admins('hotel-a'); perform test.check(false, 'painel: owner NÃO lista admins (nem do próprio hotel) pela plataforma');
exception when insufficient_privilege then perform test.check(true, 'painel: owner NÃO lista admins (nem do próprio hotel) pela plataforma'); end $$;
do $$ begin perform public.platform_find_user('b1@t'); perform test.check(false, 'painel: owner NÃO procura usuários (função do convite)');
exception when insufficient_privilege then perform test.check(true, 'painel: owner NÃO procura usuários (função do convite)'); end $$;
do $$ begin perform public.platform_create_hotel('hotel-novo', 'Novo'); perform test.check(false, 'painel: owner NÃO cria hotel');
exception when insufficient_privilege then perform test.check(true, 'painel: owner NÃO cria hotel'); end $$;
do $$ begin perform public.platform_remove_admin('hotel-b', '00000000-0000-0000-0000-0000000000b1'); perform test.check(false, 'painel: owner NÃO remove admin de outro hotel');
exception when insufficient_privilege then perform test.check(true, 'painel: owner NÃO remove admin de outro hotel'); end $$;
do $$ begin perform public.platform_set_admin('hotel-a', '00000000-0000-0000-0000-0000000000cc', 'admin'); perform test.check(false, 'painel: owner NÃO adiciona admin nem no próprio hotel pela plataforma');
exception when insufficient_privilege then perform test.check(true, 'painel: owner NÃO adiciona admin nem no próprio hotel pela plataforma'); end $$;

-- Admin de 2 hotéis: cada vínculo vale só no seu hotel, com o seu papel
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000dd","aal":"aal2"}', false);
do $$ declare n int; begin update public.hotels set config = config || '{"m":1}' where id = 'hotel-oculto'; get diagnostics n = row_count;
  perform test.check(n = 1, 'multi-hotel: M edita o hotel em que é admin'); end $$;
do $$ declare n int; begin update public.hotels set config = config || '{"m":1}' where id = 'hotel-b'; get diagnostics n = row_count;
  perform test.check(n = 0, 'multi-hotel: M NÃO edita o hotel em que é só staff (papel não "vaza" entre hotéis)'); end $$;
do $$ declare n int; begin update public.hotels set config = config || '{"m":1}' where id = 'hotel-a'; get diagnostics n = row_count;
  perform test.check(n = 0, 'multi-hotel: M NÃO edita hotel sem vínculo'); end $$;
select test.check((select coalesce(bool_and(hotel_id in ('hotel-b', 'hotel-oculto')), true) from public.analytics_events), 'multi-hotel: M só lê analytics dos próprios hotéis');
do $$ begin insert into storage.objects (bucket_id, name) values ('hotel-assets', 'hotel-b/m.png');
  perform test.check(false, 'multi-hotel: M NÃO envia arquivo no hotel em que é staff');
exception when insufficient_privilege then perform test.check(true, 'multi-hotel: M NÃO envia arquivo no hotel em que é staff'); end $$;
do $$ begin perform public.platform_hotels(); perform test.check(false, 'multi-hotel: M NÃO usa /painel');
exception when insufficient_privilege then perform test.check(true, 'multi-hotel: M NÃO usa /painel'); end $$;

-- Super admin (aal2)
select set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000ff","aal":"aal2"}', false);
do $$ begin perform test.check((select count(*) from public.platform_hotels()) >= 3, 'super admin: lista todos os hotéis (nenhum hotel consegue quebrar o /painel)');
exception when others then perform test.check(false, 'super admin: lista todos os hotéis (nenhum hotel consegue quebrar o /painel) — ' || sqlerrm); end $$;
select test.check((select count(*) from public.platform_errors(7)) >= 2, 'erros: super admin vê os erros agrupados');
select test.check((select has_password from public.platform_find_user('a1@t')), 'convite: quem tem senha aparece com has_password');
select test.check((select signed_in and not has_password from public.platform_find_user('N@t ')), 'convite: quem abriu o link mas não criou senha ainda recebe link novo');
do $$ begin perform public.platform_reset_2fa(auth.uid()); perform test.check(false, 'super admin: NÃO reseta a própria 2FA pelo painel');
exception when others then perform test.check(true, 'super admin: NÃO reseta a própria 2FA pelo painel'); end $$;
do $$ begin perform public.platform_create_hotel('painel', 'x'); perform test.check(false, 'super admin: endereço reservado é recusado');
exception when others then perform test.check(true, 'super admin: endereço reservado é recusado'); end $$;
do $$ begin perform public.platform_set_admin('hotel-a', auth.uid(), 'deus'); perform test.check(false, 'super admin: papel inválido é recusado');
exception when others then perform test.check(true, 'super admin: papel inválido é recusado'); end $$;
select public.platform_set_admin('hotel-a', '00000000-0000-0000-0000-0000000000a3', 'admin');
select public.platform_reset_2fa('00000000-0000-0000-0000-0000000000b1');
select public.platform_set_listed('hotel-a', false);
select test.check((select count(*) from public.platform_audit_log() where actor_email = 'p@t'
                   and action in ('admin.role', 'user.reset_2fa', 'hotel.listed_off')) = 3,
                  'auditoria: super admin vê troca de cargo, reset de 2FA e vitrine com quem fez');
select test.check((select count(*) from public.platform_audit_log('hotel-b')) > 0
                  and (select bool_and(hotel_id = 'hotel-b') from public.platform_audit_log('hotel-b')),
                  'auditoria: filtro por hotel funciona');
select test.check((select ok from public.platform_audit_verify()), 'auditoria: cadeia de hashes íntegra');
do $$ declare n int; begin update public.audit_log set action = 'x'; get diagnostics n = row_count;
  perform test.check(n = 0, 'auditoria: super admin NÃO altera o log');
exception when insufficient_privilege then perform test.check(true, 'auditoria: super admin NÃO altera o log'); end $$;
reset role;

-- Nem o dono do banco (postgres / service_role) altera ou apaga o log
do $$ begin update public.audit_log set action = 'x' where seq = 1;
  perform test.check(false, 'auditoria: dono do banco NÃO altera o log');
exception when insufficient_privilege then perform test.check(true, 'auditoria: dono do banco NÃO altera o log'); end $$;
do $$ begin delete from public.audit_log;
  perform test.check(false, 'auditoria: dono do banco NÃO apaga o log');
exception when insufficient_privilege then perform test.check(true, 'auditoria: dono do banco NÃO apaga o log'); end $$;
do $$ begin truncate public.audit_log;
  perform test.check(false, 'auditoria: dono do banco NÃO esvazia o log (truncate)');
exception when insufficient_privilege then perform test.check(true, 'auditoria: dono do banco NÃO esvazia o log (truncate)'); end $$;
do $$ declare n bigint; begin
  delete from public.hotels where id = 'hotel-oculto';
  select count(*) into n from public.audit_log where hotel_id = 'hotel-oculto';
  perform test.check(n >= 2, 'auditoria: apagar o hotel NÃO apaga o histórico dele (criação + exclusão)'); end $$;
-- Adulteração "por baixo" (desligando a trava) é detectada pela verificação da cadeia
do $$ declare bad bigint; begin
  alter table public.audit_log disable trigger audit_log_no_update;
  update public.audit_log set target = 'adulterado' where seq = 2;
  alter table public.audit_log enable trigger audit_log_no_update;
  perform set_config('request.jwt.claims', '{"role":"authenticated","sub":"00000000-0000-0000-0000-0000000000ff","aal":"aal2"}', true);
  select broken_at into bad from public.platform_audit_verify();
  perform test.check(bad = 2, 'auditoria: adulteração direta no banco é detectada (cadeia quebra no registro 2)'); end $$;
reset role;

-- ── Resultado ───────────────────────────────────────────────────────
\o
\pset footer off
select case when ok then 'PASS' else 'FAIL' end as "result", label as "teste" from test.results order by n;
select count(*) filter (where ok) as pass, count(*) filter (where not ok) as fail from test.results;
do $$ begin if exists (select 1 from test.results where not ok) then raise exception 'Há testes falhando.'; end if; end $$;
