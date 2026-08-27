#!/usr/bin/env bash
# rollback-vm.sh — restaura la VM del servicio de ejemplo a su último snapshot "good-*",
# tomado por provision-vm.sh tras un despliegue exitoso.
#
# Uso:
#   ./rollback-vm.sh [vagrant|kvm]
# Si no se indica provider, se usa el registrado en state/vm-provider.txt.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

VM_DIR="$ROOT_DIR/vm"
STATE_DIR="$ROOT_DIR/state"
PROVIDER_FILE="$STATE_DIR/vm-provider.txt"

VM_PROVIDER="${1:-$( [[ -f "$PROVIDER_FILE" ]] && cat "$PROVIDER_FILE" || echo vagrant )}"

log_warn "Iniciando ROLLBACK de VM con provider=$VM_PROVIDER"

case "$VM_PROVIDER" in
  vagrant)
    require_cmd vagrant
    cd "$VM_DIR"
    LAST_SNAPSHOT="$(vagrant snapshot list 2>/dev/null | grep '^good-' | sort | tail -n1 || true)"
    [[ -n "$LAST_SNAPSHOT" ]] || fail "no hay snapshots 'good-*' disponibles para restaurar"

    log_info "Restaurando snapshot $LAST_SNAPSHOT"
    vagrant snapshot restore "$LAST_SNAPSHOT" || fail "vagrant snapshot restore falló"
    ;;

  kvm)
    require_cmd virsh
    LAST_SNAPSHOT="$(virsh snapshot-list ejemplo-servicio-vm --name 2>/dev/null | grep '^good-' | sort | tail -n1 || true)"
    [[ -n "$LAST_SNAPSHOT" ]] || fail "no hay snapshots 'good-*' disponibles en libvirt"

    log_info "Restaurando snapshot $LAST_SNAPSHOT con virsh"
    virsh snapshot-revert ejemplo-servicio-vm "$LAST_SNAPSHOT" || fail "virsh snapshot-revert falló"
    ;;

  *)
    fail "VM_PROVIDER inválido: $VM_PROVIDER"
    ;;
esac

log_info "Verificando salud tras el rollback"
if curl -fsS --retry 10 --retry-delay 3 http://localhost:3000/health >/dev/null 2>&1; then
  log_success "Rollback de VM completado y verificado"
else
  fail "la VM restaurada no respondió saludable — requiere intervención manual" 2
fi
