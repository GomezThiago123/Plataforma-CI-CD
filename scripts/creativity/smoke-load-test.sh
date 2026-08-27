#!/usr/bin/env bash
# smoke-load-test.sh — (opcional/creatividad) genera tráfico sintético contra el
# servicio recién desplegado y valida la tasa de error vía /metrics antes de promover
# a producción. Pensado como paso extra en verify_staging.
#
# Uso:
#   ./smoke-load-test.sh <base-url> [n-requests] [umbral-error-%]
#
# Ejemplo:
#   ./smoke-load-test.sh http://staging.internal:3000 200 2

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

BASE_URL="${1:?uso: smoke-load-test.sh <base-url> [n-requests] [umbral-error-%]}"
N_REQUESTS="${2:-200}"
ERROR_THRESHOLD="${3:-2}"

require_cmd curl

log_info "Generando $N_REQUESTS requests sintéticas contra $BASE_URL/visitas"

OK_COUNT=0
FAIL_COUNT=0
for _ in $(seq 1 "$N_REQUESTS"); do
  if curl -fsS -o /dev/null "$BASE_URL/visitas"; then
    OK_COUNT=$((OK_COUNT + 1))
  else
    FAIL_COUNT=$((FAIL_COUNT + 1))
  fi
done

TOTAL=$((OK_COUNT + FAIL_COUNT))
ERROR_RATE=$(( FAIL_COUNT * 100 / TOTAL ))

log_info "Resultado: $OK_COUNT OK, $FAIL_COUNT fallidas de $TOTAL ($ERROR_RATE% error)"

if (( ERROR_RATE > ERROR_THRESHOLD )); then
  fail "tasa de error ($ERROR_RATE%) supera el umbral permitido ($ERROR_THRESHOLD%) — no promover a producción"
fi

log_success "Smoke/load test dentro del umbral aceptable ($ERROR_RATE% <= $ERROR_THRESHOLD%)"
