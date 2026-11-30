#!/usr/bin/env bash
# Teste de carga LEVE no caminho de leitura do hóspede (só leitura, servido por CDN — não grava no banco).
# 200 requisições/s por 20 s em cada alvo ≈ 8 mil acessos. Uso: ./scripts/loadtest.sh [hotel-id]
set -euo pipefail
HOTEL="${1:-apartamento-solenne-residence}"
set -a; . "$(dirname "$0")/../.env.local"; set +a
SB="${VITE_SUPABASE_URL%/}"
for url in "https://hotelguia.com.br/$HOTEL" "$SB/storage/v1/object/public/hotel-assets/$HOTEL/config.json"; do
  echo "== $url"
  npx -y autocannon@7.15.0 -c 50 -R 200 -d 20 "$url"
done
