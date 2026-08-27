#!/usr/bin/env bash
# send-notification.sh — envía una notificación interna (webhook estilo Slack/Mattermost)
# sobre el resultado de un job del pipeline. No falla el pipeline si la notificación falla.
#
# Uso:
#   ./send-notification.sh <success|failure|warning> "<mensaje>"
#
# Variables de entorno:
#   NOTIFY_WEBHOOK_URL — URL del webhook interno (Mattermost/Slack-compatible). Si no está
#                        definida, el mensaje solo se loguea (modo degradado, no rompe el pipeline).

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

STATUS="${1:?uso: send-notification.sh <success|failure|warning> <mensaje>}"
MESSAGE="${2:?falta el mensaje a notificar}"

case "$STATUS" in
  success) ICON="✅" ;;
  failure) ICON="🔴" ;;
  warning) ICON="⚠️" ;;
  *) ICON="ℹ️" ;;
esac

FULL_MESSAGE="${ICON} [${CI_PROJECT_NAME:-plataforma-ci-cd}] ${MESSAGE} (pipeline ${CI_PIPELINE_ID:-local}, ref ${CI_COMMIT_REF_NAME:-N/A})"

if [[ -z "${NOTIFY_WEBHOOK_URL:-}" ]]; then
  log_warn "NOTIFY_WEBHOOK_URL no configurada, solo se loguea la notificación"
  log_info "$FULL_MESSAGE"
  exit 0
fi

PAYLOAD="$(printf '{"text": "%s"}' "$(echo "$FULL_MESSAGE" | sed 's/"/\\"/g')")"

if curl -fsS -X POST -H 'Content-Type: application/json' -d "$PAYLOAD" "$NOTIFY_WEBHOOK_URL" >/dev/null; then
  log_success "Notificación enviada: $FULL_MESSAGE"
else
  log_warn "No se pudo enviar la notificación al webhook (se continúa igual, esto no debe romper el pipeline)"
fi
