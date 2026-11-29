#!/usr/bin/env bash
# Roda os testes de segurança do banco num Postgres LOCAL descartável (nunca no projeto de produção).
# Uso: PGHOST=127.0.0.1 PGPORT=5432 PGUSER=postgres ./supabase/tests/run.sh
# Cria o banco "hg_security_test", aplica o stub do Supabase + cada migration DUAS vezes seguidas (testa
# que são idempotentes), roda security_test.sql e apaga o banco no fim.
# O stub usa o padrão ANTIGO de permissões do Supabase (tudo liberado para anon/authenticated e só o RLS
# protegendo) — o pior caso; o projeto de produção é mais restrito.
set -euo pipefail
cd "$(dirname "$0")/../.."
DB=hg_security_test
psql -q -d postgres -c "drop database if exists $DB" -c "create database $DB"
trap 'psql -q -d postgres -c "drop database if exists $DB" >/dev/null' EXIT
{
  cat supabase/tests/00_supabase_stub.sql
  for f in supabase/migrations/*.sql; do echo "\\echo == $f"; cat "$f"; echo; cat "$f"; echo; done
} | psql -q -d $DB -v ON_ERROR_STOP=1 2>&1 | grep -v -e 'NOTICE' -e 'wal_level' -e 'HINT' -e '^$'
psql -d $DB -v ON_ERROR_STOP=1 -f supabase/tests/security_test.sql
