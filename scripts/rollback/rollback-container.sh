#!/usr/bin/env bash
# rollback-container.sh — vuelve a desplegar la última imagen conocida como buena
# (la última que pasó el health-check en deploy-container.sh) para un ambiente dado.
#
# Uso:
#   ./rollback-container.sh <staging|production> [service-name] [health-url]

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

ENVIRONMENT="${1:?uso: rollback-container.sh <staging|production>}"
SERVICE_NAME="${2:-ejemplo-servicio}"
HEALTH_URL="${3:-http://localhost:3000/health}"

STATE_DIR="$ROOT_DIR/state"
CURRENT_FILE="$STATE_DIR/${ENVIRONMENT}-current-image.txt"

[[ -f "$CURRENT_FILE" ]] || fail "no hay una imagen 'buena' registrada para $ENVIRONMENT en $CURRENT_FILE — no se puede hacer rollback automático"

LAST_GOOD_IMAGE="$(cat "$CURRENT_FILE")"
[[ -n "$LAST_GOOD_IMAGE" ]] || fail "el registro de última imagen buena está vacío para $ENVIRONMENT"

log_warn "Iniciando ROLLBACK de '$ENVIRONMENT' hacia la última imagen conocida como buena: $LAST_GOOD_IMAGE"

# Reutiliza deploy-container.sh: si el rollback también falla su propio health-check,
# el pipeline debe escalar (alerta crítica), no reintentar en loop.
if "$SCRIPT_DIR/../deploy/deploy-container.sh" "$ENVIRONMENT" "$LAST_GOOD_IMAGE" "$SERVICE_NAME" "$HEALTH_URL"; then
  log_success "Rollback de '$ENVIRONMENT' completado. Servicio corriendo con $LAST_GOOD_IMAGE"
  exit 0
else
  fail "el rollback de '$ENVIRONMENT' también falló su verificación de salud — requiere intervención manual" 2
fi
