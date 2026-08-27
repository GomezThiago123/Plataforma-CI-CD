#!/usr/bin/env bash
# backup-restore.sh — respalda (o restaura) el estado persistente del servicio
# (datos de Redis) antes de un despliegue a producción.
#
# Uso:
#   ./backup-restore.sh backup  <environment>
#   ./backup-restore.sh restore <environment> <archivo-backup.rdb>

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

ACTION="${1:?uso: backup-restore.sh <backup|restore> <environment> [archivo]}"
ENVIRONMENT="${2:?falta el ambiente (staging|production)}"

require_cmd docker

BACKUP_DIR="$ROOT_DIR/backups/$ENVIRONMENT"
mkdir -p "$BACKUP_DIR"
CONTAINER_NAME="ejemplo-servicio-${ENVIRONMENT}-redis-1"

case "$ACTION" in
  backup)
    TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
    DEST="$BACKUP_DIR/redis-${TIMESTAMP}.rdb"

    log_info "Forzando snapshot de Redis (BGSAVE) en $CONTAINER_NAME"
    docker exec "$CONTAINER_NAME" redis-cli SAVE \
      || fail "no se pudo ejecutar SAVE en $CONTAINER_NAME (¿está corriendo?)"

    log_info "Copiando dump.rdb a $DEST"
    docker cp "${CONTAINER_NAME}:/data/dump.rdb" "$DEST" \
      || fail "no se pudo copiar el dump.rdb del contenedor"

    log_success "Backup completado: $DEST"
    echo "$DEST" > "$BACKUP_DIR/latest.txt"
    ;;

  restore)
    SOURCE="${3:-$(cat "$BACKUP_DIR/latest.txt" 2>/dev/null || true)}"
    [[ -n "$SOURCE" && -f "$SOURCE" ]] || fail "no se especificó (o no existe) el archivo de backup a restaurar"

    log_warn "Restaurando $SOURCE en $CONTAINER_NAME (esto reinicia el contenedor Redis)"
    docker cp "$SOURCE" "${CONTAINER_NAME}:/data/dump.rdb" \
      || fail "no se pudo copiar el backup al contenedor"
    docker restart "$CONTAINER_NAME" \
      || fail "no se pudo reiniciar $CONTAINER_NAME tras restaurar el backup"

    log_success "Restauración completada desde $SOURCE"
    ;;

  *)
    fail "acción inválida: $ACTION (usar 'backup' o 'restore')"
    ;;
esac
