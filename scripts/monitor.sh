#!/usr/bin/env bash
# Monitor de disponibilidade, erros e consumo. Roda a cada 10 min no GitHub Actions (.github/workflows/monitor.yml)
# e falha quando algo está errado — o GitHub manda e-mail. Também roda local:
#   SUPABASE_URL=https://xxx.supabase.co SUPABASE_PUBLISHABLE_KEY=sb_publishable_... ./scripts/monitor.sh
set -uo pipefail

SITE="${SITE_URL:-https://hotelguia.com.br}"
HOTEL="${MONITOR_HOTEL:-apartamento-solenne-residence}"
if [[ -z "${SUPABASE_URL:-}" || -z "${SUPABASE_PUBLISHABLE_KEY:-}" ]]; then
  echo "❌ Faltam as variáveis SUPABASE_URL e/ou SUPABASE_PUBLISHABLE_KEY."
  echo "   GitHub → Settings → Secrets and variables → Actions → aba Variables → Repository variables."
  exit 1
fi
SB="${SUPABASE_URL%/}"
KEY="$SUPABASE_PUBLISHABLE_KEY"
# Limites de alerta. Supabase Free: banco 500 MB, Storage 1 GB — avisa com folga, antes de travar.
MAX_ERRORS_1H="${MAX_ERRORS_1H:-20}"
MAX_DB_MB="${MAX_DB_MB:-400}"
MAX_STORAGE_MB="${MAX_STORAGE_MB:-800}"
EXPECTED_SCHEMA="$(grep -oP 'EXPECTED_SCHEMA = \K\d+' "$(dirname "$0")/../src/lib/schema.ts")"

fail=0
ok() { printf '  ✅ %s\n' "$1"; }
bad() { printf '  ❌ %s\n' "$1"; fail=1; }
get() { curl -sS --max-time 20 --retry 2 --retry-delay 5 "$@"; }

echo "Site"
html="$(get "$SITE/" -w '\n%{http_code}')" || true
[[ "${html##*$'\n'}" == 200 && "$html" == *'id="root"'* ]] && ok "página inicial" || bad "página inicial (HTTP ${html##*$'\n'})"
js="$(grep -oE '/assets/index-[^"]+\.js' <<<"$html" | head -1)"
code="$(get -o /dev/null -w '%{http_code}' "$SITE$js")"
[[ -n "$js" && "$code" == 200 ]] && ok "bundle $js" || bad "bundle do site (HTTP $code)"
code="$(get -o /dev/null -w '%{http_code}' "$SITE/$HOTEL")"
[[ "$code" == 200 ]] && ok "portal /$HOTEL" || bad "portal /$HOTEL (HTTP $code)"
code="$(get -o /dev/null -w '%{http_code}' "$SB/storage/v1/object/public/hotel-assets/$HOTEL/config.json")"
[[ "$code" == 200 ]] && ok "conteúdo do hotel no CDN" || bad "config.json do hotel no CDN (HTTP $code)"

echo "Banco (Supabase)"
health="$(get -X POST "$SB/rest/v1/rpc/health" -H "apikey: $KEY" -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' -d '{}' -w '\n%{http_code}')" || true
status="${health##*$'\n'}"; health="${health%$'\n'*}"
if [[ "$status" != 200 ]]; then
  bad "health() (HTTP $status): $health"
else
  val() { python3 -c "import json,sys; print(json.loads(sys.argv[1]).get(sys.argv[2], ''))" "$health" "$1"; }
  schema="$(val schema)"; errors="$(val errors_1h)"; db="$(val db_mb)"; st="$(val storage_mb)"
  [[ "$schema" -ge "$EXPECTED_SCHEMA" ]] && ok "migrations em dia (versão $schema)" || bad "banco na versão $schema, o site espera $EXPECTED_SCHEMA — rode a migration que falta"
  [[ "${errors%.*}" -le "$MAX_ERRORS_1H" ]] && ok "erros na última hora: $errors" || bad "$errors erros de JavaScript na última hora (limite $MAX_ERRORS_1H) — veja /painel → Erros do site"
  [[ "${db%.*}" -le "$MAX_DB_MB" ]] && ok "banco: ${db} MB" || bad "banco com ${db} MB (alerta em $MAX_DB_MB MB; Free trava em 500 MB)"
  [[ "${st%.*}" -le "$MAX_STORAGE_MB" ]] && ok "storage: ${st} MB" || bad "storage com ${st} MB (alerta em $MAX_STORAGE_MB MB; Free trava em 1 GB)"
fi

exit $fail
