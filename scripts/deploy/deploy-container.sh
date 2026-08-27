#!/usr/bin/env bash
# deploy-container.sh — despliega el servicio en contenedor a un ambiente (staging|production)
# usando Docker Compose, y verifica su salud antes de darlo por bueno.
#
# Uso:
#   ./deploy-container.sh <staging|production> <image-tag> [service-name] [health-url]
#
# Ejemplo:
#   ./deploy-container.sh staging registry.local/ejemplo-servicio:abc1234

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

ENVIRONMENT="${1:?uso: deploy-container.sh <staging|production> <image-tag>}"
IMAGE_TAG="${2:?falta el tag de imagen a desplegar}"
SERVICE_NAME="${3:-ejemplo-servicio}"
HEALTH_URL="${4:-http://localhost:3000/health}"

require_cmd docker

case "$ENVIRONMENT" in
  staging|production) ;;
  *) fail "ambiente inválido: $ENVIRONMENT (usar 'staging' o 'production')" ;;
esac

COMPOSE_FILE="$ROOT_DIR/deploy/docker-compose.${ENVIRONMENT}.yml"
[[ -f "$COMPOSE_FILE" ]] || fail "no existe el compose file: $COMPOSE_FILE"

STATE_DIR="$ROOT_DIR/state"
mkdir -p "$STATE_DIR"
CURRENT_FILE="$STATE_DIR/${ENVIRONMENT}-current-image.txt"
PREVIOUS_FILE="$STATE_DIR/${ENVIRONMENT}-previous-image.txt"

# Guarda la imagen actual como "previa" antes de sobreescribirla, para poder hacer rollback.
if [[ -f "$CURRENT_FILE" ]]; then
  cp "$CURRENT_FILE" "$PREVIOUS_FILE"
  log_info "Imagen previa registrada: $(cat "$PREVIOUS_FILE")"
fi

export IMAGE_TAG SERVICE_NAME
log_info "Desplegando $SERVICE_NAME:$IMAGE_TAG en '$ENVIRONMENT' con $COMPOSE_FILE"

if ! docker compose -f "$COMPOSE_FILE" -p "${SERVICE_NAME}-${ENVIRONMENT}" up -d --remove-orphans; then
  fail "docker compose up falló para $ENVIRONMENT"
fi

# --- Verificación de salud con reintentos (sin la cual no se considera desplegado) ---
MAX_RETRIES=10
RETRY_DELAY=3
log_info "Verificando salud en $HEALTH_URL (hasta $MAX_RETRIES intentos)"
for attempt in $(seq 1 "$MAX_RETRIES"); do
  if curl -fsS "$HEALTH_URL" >/dev/null 2>&1; then
    log_success "Servicio saludable tras $attempt intento(s)"
    echo "$IMAGE_TAG" > "$CURRENT_FILE"
    log_success "Despliegue de $ENVIRONMENT completado con $IMAGE_TAG"
    exit 0
  fi
  log_warn "Intento $attempt/$MAX_RETRIES falló, reintentando en ${RETRY_DELAY}s"
  sleep "$RETRY_DELAY"
done

fail "el servicio no respondió saludable en $ENVIRONMENT tras $MAX_RETRIES intentos — se requiere rollback"
