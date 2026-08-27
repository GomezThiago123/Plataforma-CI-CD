#!/usr/bin/env bash
# install-app.sh — provisioner compartido por Vagrant (VirtualBox/libvirt) para dejar
# la VM en el mismo estado que describe cloud-init/user-data.yaml en KVM/Proxmox.
set -euo pipefail

IMAGE_TAG="${IMAGE_TAG:-ejemplo-servicio:latest}"
APP_DIR=/opt/ejemplo-servicio

echo "[install-app] instalando Docker, ClamAV y node_exporter"
apt-get update -y
apt-get install -y docker.io docker-compose-plugin curl clamav clamav-daemon prometheus-node-exporter
systemctl enable --now docker
systemctl enable --now prometheus-node-exporter || echo "[install-app] no se pudo iniciar node_exporter, se continúa (no bloquea el despliegue de la app)"

mkdir -p "$APP_DIR"
cat > "$APP_DIR/docker-compose.yml" <<EOF
services:
  ejemplo-servicio:
    image: ${IMAGE_TAG}
    restart: unless-stopped
    ports:
      - "3000:3000"
    environment:
      - REDIS_URL=redis://redis:6379
    depends_on: [redis]
  redis:
    image: redis:7-alpine
    restart: unless-stopped
    volumes:
      - redis-data:/data
volumes:
  redis-data:
EOF

echo "[install-app] escaneando la app con ClamAV antes de levantarla"
freshclam || true
systemctl enable --now clamav-daemon || true
clamscan -r "$APP_DIR" --infected --remove || true

echo "[install-app] levantando servicios"
cd "$APP_DIR" && docker compose up -d

echo "[install-app] verificando salud"
curl -fsS --retry 10 --retry-delay 3 http://localhost:3000/health \
  || { echo "[install-app] health check falló" >&2; exit 1; }

echo "[install-app] listo"
