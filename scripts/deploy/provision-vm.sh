#!/usr/bin/env bash
# provision-vm.sh — aprovisiona la VM del servicio de ejemplo.
#
# Soporta dos modos vía VM_PROVIDER:
#   vagrant (default) → usa vm/Vagrantfile con VirtualBox/libvirt. Ideal para demo local.
#   kvm               → genera una seed ISO de cloud-init (NoCloud) y la usa con virt-install.
#                        Pensado para KVM/Proxmox reales.
#
# Uso:
#   ./provision-vm.sh <image-tag> [vagrant|kvm]
#
# Ejemplo:
#   ./provision-vm.sh registry.local/ejemplo-servicio:abc1234 vagrant

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
# shellcheck source=../lib/common.sh
source "$SCRIPT_DIR/../lib/common.sh"

IMAGE_TAG="${1:?uso: provision-vm.sh <image-tag> [vagrant|kvm]}"
VM_PROVIDER="${2:-vagrant}"
VM_DIR="$ROOT_DIR/vm"
STATE_DIR="$ROOT_DIR/state"
mkdir -p "$STATE_DIR"

case "$VM_PROVIDER" in
  vagrant)
    require_cmd vagrant
    log_info "Aprovisionando VM con Vagrant (IMAGE_TAG=$IMAGE_TAG)"
    ( cd "$VM_DIR" && IMAGE_TAG="$IMAGE_TAG" vagrant up --provision ) \
      || fail "vagrant up/provision falló"

    # Snapshot post-deploy exitoso, usado por rollback-vm.sh
    ( cd "$VM_DIR" && vagrant snapshot save "good-$(date +%Y%m%d%H%M%S)" ) \
      || log_warn "no se pudo tomar snapshot (¿plugin vagrant no soporta snapshots en este provider?)"
    ;;

  kvm)
    require_cmd virt-install
    require_cmd cloud-localds
    export IMAGE_TAG
    export SSH_PUBLIC_KEY="${SSH_PUBLIC_KEY:?definí SSH_PUBLIC_KEY para el modo kvm}"

    SEED_ISO="$STATE_DIR/seed-$(date +%s).iso"
    RENDERED_USER_DATA="$STATE_DIR/user-data.rendered.yaml"

    log_info "Renderizando cloud-init user-data con IMAGE_TAG=$IMAGE_TAG"
    envsubst < "$VM_DIR/cloud-init/user-data.yaml" > "$RENDERED_USER_DATA"

    log_info "Generando seed ISO de cloud-init en $SEED_ISO"
    cloud-localds "$SEED_ISO" "$RENDERED_USER_DATA" "$VM_DIR/cloud-init/meta-data.yaml" \
      || fail "no se pudo generar la seed ISO de cloud-init"

    log_info "Creando/actualizando la VM con virt-install"
    virt-install \
      --name ejemplo-servicio-vm \
      --memory 1024 --vcpus 1 \
      --disk size=10 \
      --disk path="$SEED_ISO",device=cdrom \
      --os-variant ubuntu22.04 \
      --network bridge=virbr0 \
      --import --noautoconsole \
      || fail "virt-install falló"

    log_info "Tomando snapshot 'good' post-provision con virsh"
    virsh snapshot-create-as ejemplo-servicio-vm good-"$(date +%Y%m%d%H%M%S)" \
      || log_warn "no se pudo tomar snapshot con virsh"
    ;;

  *)
    fail "VM_PROVIDER inválido: $VM_PROVIDER (usar 'vagrant' o 'kvm')"
    ;;
esac

echo "$VM_PROVIDER" > "$STATE_DIR/vm-provider.txt"
log_success "provision-vm.sh completado con provider=$VM_PROVIDER, IMAGE_TAG=$IMAGE_TAG"
