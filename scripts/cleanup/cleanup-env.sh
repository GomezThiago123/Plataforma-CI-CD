#!/usr/bin/env bash
# cleanup-env.sh — limpia recursos previos antes/después de un ciclo de pipeline:
# contenedores detenidos, imágenes huérfanas y snapshots de VM viejos (deja los N últimos).
#
# Uso:
#   ./cleanup-env.sh [snapshots-a-conservar]

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

KEEP_SNAPSHOTS="${1:-3}"

if command -v docker >/dev/null 2>&1; then
  log_info "Eliminando contenedores detenidos"
  docker container prune -f | tee -a "$LOG_FILE" || log_warn "docker container prune falló (¿sin permisos?)"

  log_info "Eliminando imágenes dangling (sin tag)"
  docker image prune -f | tee -a "$LOG_FILE" || log_warn "docker image prune falló"
else
  log_warn "docker no disponible, se omite limpieza de contenedores/imágenes"
fi

STATE_DIR="$ROOT_DIR/state"
PROVIDER_FILE="$STATE_DIR/vm-provider.txt"
VM_PROVIDER="$( [[ -f "$PROVIDER_FILE" ]] && cat "$PROVIDER_FILE" || echo "" )"

if [[ "$VM_PROVIDER" == "vagrant" ]] && command -v vagrant >/dev/null 2>&1; then
  log_info "Conservando los últimos $KEEP_SNAPSHOTS snapshots 'good-*' de Vagrant, borrando el resto"
  cd "$ROOT_DIR/vm"
  mapfile -t OLD_SNAPSHOTS < <(vagrant snapshot list 2>/dev/null | grep '^good-' | sort | head -n -"$KEEP_SNAPSHOTS" || true)
  for snap in "${OLD_SNAPSHOTS[@]:-}"; do
    [[ -z "$snap" ]] && continue
    log_info "Borrando snapshot antiguo: $snap"
    vagrant snapshot delete "$snap" || log_warn "no se pudo borrar snapshot $snap"
  done
elif [[ "$VM_PROVIDER" == "kvm" ]] && command -v virsh >/dev/null 2>&1; then
  log_info "Conservando los últimos $KEEP_SNAPSHOTS snapshots 'good-*' de libvirt, borrando el resto"
  mapfile -t OLD_SNAPSHOTS < <(virsh snapshot-list ejemplo-servicio-vm --name 2>/dev/null | grep '^good-' | sort | head -n -"$KEEP_SNAPSHOTS" || true)
  for snap in "${OLD_SNAPSHOTS[@]:-}"; do
    [[ -z "$snap" ]] && continue
    log_info "Borrando snapshot antiguo: $snap"
    virsh snapshot-delete ejemplo-servicio-vm "$snap" || log_warn "no se pudo borrar snapshot $snap"
  done
else
  log_info "Sin proveedor de VM activo registrado, se omite limpieza de snapshots"
fi

log_success "cleanup-env.sh completado"
