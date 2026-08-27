#!/usr/bin/env bash
# build-image.sh — construye y (opcionalmente) publica la imagen Docker de un servicio.
#
# Uso:
#   ./build-image.sh <ruta-app> <nombre-imagen> [tag] [--push]
#
# Ejemplo:
#   ./build-image.sh apps/ejemplo-servicio ejemplo-servicio "$CI_COMMIT_SHORT_SHA" --push
#
# Variables de entorno esperadas si se usa --push:
#   REGISTRY_URL, REGISTRY_USER, REGISTRY_PASSWORD

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

APP_PATH="${1:?falta la ruta de la aplicación, ej: apps/ejemplo-servicio}"
IMAGE_NAME="${2:?falta el nombre de la imagen}"
TAG="${3:-latest}"
PUSH=false
[[ "${4:-}" == "--push" ]] && PUSH=true

require_cmd docker

[[ -d "$APP_PATH" ]] || fail "no existe el directorio de la app: $APP_PATH"
[[ -f "$APP_PATH/Dockerfile" ]] || fail "no se encontró Dockerfile en $APP_PATH"

FULL_LOCAL_TAG="${IMAGE_NAME}:${TAG}"

log_info "Construyendo imagen $FULL_LOCAL_TAG desde $APP_PATH"
if ! docker build -t "$FULL_LOCAL_TAG" "$APP_PATH"; then
  fail "falló el build de la imagen $FULL_LOCAL_TAG"
fi
log_success "Imagen construida: $FULL_LOCAL_TAG"

if $PUSH; then
  require_env REGISTRY_URL REGISTRY_USER REGISTRY_PASSWORD

  REMOTE_TAG="${REGISTRY_URL}/${IMAGE_NAME}:${TAG}"
  log_info "Autenticando contra el registry $REGISTRY_URL"
  echo "$REGISTRY_PASSWORD" | docker login "$REGISTRY_URL" -u "$REGISTRY_USER" --password-stdin \
    || fail "no se pudo autenticar contra $REGISTRY_URL"

  docker tag "$FULL_LOCAL_TAG" "$REMOTE_TAG"
  log_info "Publicando $REMOTE_TAG"
  if ! docker push "$REMOTE_TAG"; then
    fail "falló el push de $REMOTE_TAG"
  fi
  log_success "Imagen publicada: $REMOTE_TAG"

  # Registra el último tag publicado exitosamente; lo usa rollback-container.sh
  echo "$REMOTE_TAG" >> "$LOG_DIR/last-successful-images.txt"
fi

log_success "build-image.sh completado"
