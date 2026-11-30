#!/usr/bin/env bash
# ════════════════════════════════════════════════════════════════════
#  Backup + TESTE DE RESTAURAÇÃO.
#  1. Copia o banco de produção (schema public + usuários) e TODAS as fotos/arquivos do Storage para
#     backups/<data>/ (fica só no seu computador — a pasta está no .gitignore; contém e-mails dos admins).
#  2. Restaura essa cópia num Postgres temporário criado aqui mesmo (nada é escrito na produção).
#  3. Confere: mesma versão do banco, mesmos hotéis, admins e conteúdo (hash de cada config), e roda os
#     testes de segurança em cima da cópia (as regras de acesso sobreviveram à restauração?).
#  4. Mostra quanto tempo a restauração levou.
#
#  Uso (a connection string fica em Supabase → Connect → "Session pooler"; troque [YOUR-PASSWORD]):
#    SUPABASE_DB_URL='postgresql://postgres.xxxx:SENHA@aws-0-sa-east-1.pooler.supabase.com:5432/postgres' \
#      ./scripts/restore-test.sh
#  Opcional: SKIP_FILES=1 pula o download das fotos.
#
#  Precisa do Postgres instalado (pg_dump/initdb) na MESMA versão do Supabase ou mais nova.
#  Depois de uma restauração REAL num projeto novo, rode também o bloco do pg_cron do 0007 e o
#  "Tempo real" do 0001 (publication supabase_realtime).
#  Não inclui: agendamentos do pg_cron e Edge Functions (estão no repositório) e configurações do
#  painel do Supabase (Auth, SMTP, CAPTCHA).
# ════════════════════════════════════════════════════════════════════
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${SUPABASE_DB_URL:?defina SUPABASE_DB_URL (Supabase → Connect → Session pooler)}"

t0=$(date +%s)
log() { printf '\n▶ %s\n' "$*"; }
q() { psql "$SRC" -X -At -v ON_ERROR_STOP=1 -c "$1"; }

# ── Versão do Postgres ──────────────────────────────────────────────
server_major=$(q "show server_version_num" | cut -c1-2)
BIN=""
for v in $(ls /usr/lib/postgresql 2>/dev/null | sort -rn); do
  if [[ "$v" -ge "$server_major" ]]; then BIN="/usr/lib/postgresql/$v/bin"; break; fi
done
if [[ -z "$BIN" ]]; then
  echo "O Supabase usa Postgres $server_major; instale as ferramentas dessa versão:"
  echo "  sudo apt install -y postgresql-common && sudo /usr/share/postgresql-common/pgdg/apt.postgresql.org.sh -y"
  echo "  sudo apt install -y postgresql-$server_major"
  exit 1
fi
echo "Postgres do Supabase: $server_major · ferramentas locais: $BIN"

# ── 1. Backup ───────────────────────────────────────────────────────
OUT="backups/$(date +%Y-%m-%d-%H%M)"
mkdir -p "$OUT"
log "Backup em $OUT"
q "select json_object_agg(t, n) from (
     select 'hotels' t, count(*) n from public.hotels union all
     select 'hotel_admins', count(*) from public.hotel_admins union all
     select 'platform_admins', count(*) from public.platform_admins union all
     select 'hotel_config_versions', count(*) from public.hotel_config_versions union all
     select 'analytics_daily', count(*) from public.analytics_daily union all
     select 'analytics_events', count(*) from public.analytics_events union all
     select 'audit_log', count(*) from public.audit_log) x" > "$OUT/counts.json"
q "select id || ' ' || coalesce(md5(config::text), '-') from public.hotels order by id" > "$OUT/config_hashes.txt"
q "select public.app_schema_version()" > "$OUT/schema_version.txt"

"$BIN/pg_dump" "$SRC" --schema=public --no-owner --format=custom --file="$OUT/public.dump"
psql "$SRC" -X -q -v ON_ERROR_STOP=1 \
  -c "\copy (select id, email, last_sign_in_at from auth.users) to '$OUT/auth_users.csv' csv" \
  -c "\copy (select user_id, status from auth.mfa_factors) to '$OUT/auth_mfa.csv' csv" \
  -c "\copy (select id, name, public, file_size_limit, allowed_mime_types from storage.buckets) to '$OUT/storage_buckets.csv' csv" \
  -c "\copy (select bucket_id, name, metadata from storage.objects) to '$OUT/storage_objects.csv' csv"
# As regras de acesso do Storage ficam no schema "storage", fora do dump acima — sem elas, a cópia
# restaurada deixaria qualquer admin mexer nos arquivos de qualquer hotel.
q "select format('drop policy if exists %I on %I.%I; create policy %I on %I.%I as %s for %s to %s%s%s;',
          policyname, schemaname, tablename, policyname, schemaname, tablename, permissive, cmd,
          array_to_string(roles, ', '),
          case when qual is not null then ' using (' || qual || ')' else '' end,
          case when with_check is not null then ' with check (' || with_check || ')' else '' end)
   from pg_policies where schemaname = 'storage'" > "$OUT/storage_policies.sql"
echo "banco: $(du -h "$OUT/public.dump" | cut -f1) · $(wc -l < "$OUT/auth_users.csv") usuários · $(wc -l < "$OUT/storage_objects.csv") arquivos no Storage"

if [[ "${SKIP_FILES:-}" != 1 ]]; then
  log "Baixando os arquivos do Storage (bucket público)"
  base="$(sed -n 's/^VITE_SUPABASE_URL=//p' .env.local 2>/dev/null | tr -d '\r"' | sed 's#/*$##')"
  [[ -n "$base" ]] || { echo "VITE_SUPABASE_URL não encontrado no .env.local"; exit 1; }
  q "select bucket_id || '/' || name from storage.objects where bucket_id in (select id from storage.buckets where public)" |
    while IFS= read -r path; do
      mkdir -p "$OUT/files/$(dirname "$path")"
      enc="$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$path")"
      curl -sS --fail --retry 2 -o "$OUT/files/$path" "$base/storage/v1/object/public/$enc" || echo "  ⚠ falhou: $path"
    done
  echo "arquivos: $(find "$OUT/files" -type f | wc -l) · $(du -sh "$OUT/files" | cut -f1)"
fi
t_backup=$(( $(date +%s) - t0 ))

# ── 2. Restauração num Postgres temporário ──────────────────────────
log "Restaurando num Postgres temporário"
t1=$(date +%s)
TMP="$(mktemp -d)"
PORT=55499
cleanup() { "$BIN/pg_ctl" -D "$TMP/data" stop -m fast >/dev/null 2>&1 || true; rm -rf "$TMP"; }
trap cleanup EXIT
"$BIN/initdb" -D "$TMP/data" -U postgres -A trust >/dev/null
"$BIN/pg_ctl" -D "$TMP/data" -o "-p $PORT -k '' -c listen_addresses=127.0.0.1" -l "$TMP/log" -w start >/dev/null
DST="postgresql://postgres@127.0.0.1:$PORT/postgres"
r() { psql "$DST" -X -At -v ON_ERROR_STOP=1 "$@"; }

r -q -f supabase/tests/00_supabase_stub.sql 2>&1 | grep -v -e NOTICE -e wal_level -e HINT || true
# O stub imita o padrão antigo (tudo liberado); a produção não tem isso — a cópia deve ter só as permissões do backup.
r -q -c "alter default privileges in schema public revoke all on tables from anon, authenticated, service_role" \
  -c "alter default privileges in schema public revoke all on functions from anon, authenticated, service_role" \
  -c "alter default privileges in schema public revoke all on sequences from anon, authenticated, service_role"
r -q \
  -c "\copy auth.users (id, email, last_sign_in_at) from '$OUT/auth_users.csv' csv" \
  -c "\copy auth.mfa_factors (user_id, status) from '$OUT/auth_mfa.csv' csv" \
  -c "\copy storage.buckets from '$OUT/storage_buckets.csv' csv" \
  -c "\copy storage.objects (bucket_id, name, metadata) from '$OUT/storage_objects.csv' csv"
# --no-owner: os donos do Supabase (supabase_admin…) não existem aqui. Erros de extensões que só existem
# no Supabase (ex.: pg_cron, pg_graphql) são esperados e listados abaixo, não interrompem.
"$BIN/pg_restore" --dbname="$DST" --no-owner "$OUT/public.dump" 2> "$TMP/restore.err" || true
if [[ -s "$TMP/restore.err" ]]; then
  echo "avisos da restauração (o que é só do Supabase pode ser ignorado):"
  grep -E '^pg_restore: (error|warning)' "$TMP/restore.err" | sort | uniq -c | head -15
fi
r -q -f "$OUT/storage_policies.sql" 2>&1 | grep -v NOTICE || true
echo "regras do Storage restauradas: $(grep -c 'create policy' "$OUT/storage_policies.sql")"
t_restore=$(( $(date +%s) - t1 ))

# ── 3. Conferência ──────────────────────────────────────────────────
log "Conferindo a cópia restaurada"
fail=0
check() { if [[ "$2" == "$3" ]]; then printf '  ✅ %s\n' "$1"; else printf '  ❌ %s (produção: %s · restaurado: %s)\n' "$1" "$2" "$3"; fail=1; fi; }
check "versão do banco" "$(cat "$OUT/schema_version.txt")" "$(r -c 'select public.app_schema_version()')"
for t in hotels hotel_admins platform_admins hotel_config_versions analytics_daily analytics_events audit_log; do
  prod=$(python3 -c "import json,sys; print(json.load(open(sys.argv[1]))[sys.argv[2]])" "$OUT/counts.json" "$t")
  check "linhas em $t" "$prod" "$(r -c "select count(*) from public.$t")"
done
check "conteúdo de cada hotel (hash da config)" "$(md5sum < "$OUT/config_hashes.txt")" \
  "$(r -c "select id || ' ' || coalesce(md5(config::text), '-') from public.hotels order by id" | md5sum)"
hotel=$(head -1 "$OUT/config_hashes.txt" | cut -d' ' -f1)
check "portal lê o hotel '$hotel' como visitante" "1" \
  "$(r -c "set role anon" -c "select count(*) from public.hotel_public('$hotel')" | tail -1)"

log "Testes de segurança na cópia restaurada"
if r -q -f supabase/tests/security_test.sql > "$TMP/sec.out" 2>&1; then
  printf '  ✅ %s testes passaram\n' "$(grep -c PASS "$TMP/sec.out")"
else
  grep -E 'FAIL|ERROR' "$TMP/sec.out" | head -20; fail=1
fi

total=$(( $(date +%s) - t0 ))
log "Resumo"
echo "  backup: ${t_backup}s · restauração: ${t_restore}s · total: ${total}s"
echo "  cópia guardada em: $OUT"
[[ $fail == 0 ]] && echo "  RESTAURAÇÃO OK" || { echo "  RESTAURAÇÃO COM DIFERENÇAS — veja acima"; exit 1; }
