# Plataforma CI/CD on-premise con stack open source

Infraestructura propia de despliegue, CI/CD y observabilidad para aplicaciones internas,
sin depender de proveedores cloud. Ver el detalle completo de decisiones y diagramas en
[docs/arquitectura.md](docs/arquitectura.md).

## Estructura del repositorio

```
apps/ejemplo-servicio/     # API Node.js + Express con broker Redis (app de ejemplo)
docs/arquitectura.md       # Documentación de arquitectura (contenedores vs VMs, diagramas)
scripts/                   # Automatización Bash/PowerShell (build, deploy, rollback, backup...)
vm/                        # Aprovisionamiento de VM: Vagrantfile + cloud-init (KVM/Proxmox)
deploy/                    # Manifiestos de despliegue: docker-compose (staging/prod) + Helm
monitoring/                # Prometheus, Alertmanager, Grafana, Loki/Promtail
.gitlab-ci.yml             # Pipeline CI/CD (GitLab CE + Runners)
```

## Stack

| Área | Herramienta |
|---|---|
| Contenedores | Docker |
| VMs | VirtualBox/KVM vía Vagrant, o cloud-init (NoCloud) para KVM/Proxmox reales |
| CI/CD | GitLab CE + Runners |
| Registro | Harbor / Docker Registry privado |
| Monitoreo | Prometheus + Grafana + Node Exporter + Alertmanager |
| Logs | Loki + Promtail |
| Seguridad | Trivy (contenedores), ClamAV (VMs) |

## Requisitos locales para correr la demo

- Docker + Docker Compose plugin
- Node.js 20+ (solo para correr tests/lint fuera del pipeline)
- Vagrant + VirtualBox (opcional, solo para el camino `DEPLOY_TARGET=vm`)

## Demostración práctica: commit → pipeline → despliegue → monitoreo → rollback

### 1. Preparar la red compartida (una sola vez)

```bash
docker network create platform-net
```

### 2. Build local de la imagen (equivalente al job `build_image` del pipeline)

```bash
./scripts/build/build-image.sh apps/ejemplo-servicio ejemplo-servicio dev-local
```

### 3. Desplegar a "staging"

```bash
IMAGE_TAG=ejemplo-servicio:dev-local \
  ./scripts/deploy/deploy-container.sh staging ejemplo-servicio:dev-local ejemplo-servicio http://localhost:3000/health
```

Verificar:

```bash
curl http://localhost:3000/health
curl http://localhost:3000/visitas
```

### 4. Levantar el stack de monitoreo

```bash
docker compose -f monitoring/docker-compose.monitoring.yml -p platform-monitoring up -d
```

- Prometheus: http://localhost:9090
- Alertmanager: http://localhost:9093
- Grafana: http://localhost:3300 (usuario `admin`, password `admin`) → dashboard
  "Ejemplo Servicio - Plataforma CI/CD" ya provisionado.

### 5. Simular un fallo y ver el rollback automático

```bash
# Desplegar deliberadamente una imagen rota/inexistente
./scripts/deploy/deploy-container.sh staging ejemplo-servicio:una-tag-que-no-existe \
  || ./scripts/rollback/rollback-container.sh staging
```

En el pipeline real (`.gitlab-ci.yml`), este mismo flujo ocurre automáticamente: si
`deploy_staging`, `verify_staging` o `smoke_test_staging` fallan, el job `rollback_staging`
se dispara solo (`rules: when: on_failure`) y notifica el resultado.

### 6. Camino alternativo: despliegue en VM

```bash
./scripts/deploy/provision-vm.sh ejemplo-servicio:dev-local vagrant
# Rollback a snapshot previo si algo sale mal:
./scripts/rollback/rollback-vm.sh vagrant
```

En Windows, el equivalente es `scripts/deploy/provision-vm.ps1`.

## Pipeline (GitLab CE)

Ver [.gitlab-ci.yml](.gitlab-ci.yml). Etapas: `validate → build → security → deploy-staging →
verify-staging → deploy-production (manual) → rollback (on_failure) → notify`.

Variables de proyecto requeridas en GitLab (Settings → CI/CD → Variables): `REGISTRY_URL`,
`REGISTRY_USER`, `REGISTRY_PASSWORD`, `NOTIFY_WEBHOOK_URL`.

## Scripts disponibles

| Script | Qué hace |
|---|---|
| `scripts/build/build-image.sh` | Build (y push opcional) de la imagen Docker |
| `scripts/deploy/deploy-container.sh` | Despliega a staging/producción con verificación de salud |
| `scripts/deploy/provision-vm.sh` / `.ps1` | Aprovisiona la VM (Vagrant o KVM/cloud-init) |
| `scripts/rollback/rollback-container.sh` | Rollback a la última imagen buena conocida |
| `scripts/rollback/rollback-vm.sh` | Restaura la VM al último snapshot bueno |
| `scripts/backup/backup-restore.sh` | Backup/restore de los datos de Redis |
| `scripts/cleanup/cleanup-env.sh` | Limpieza de contenedores/imágenes/snapshots viejos |
| `scripts/notify/send-notification.sh` | Notificación interna (webhook) de resultado de pipeline |
| `scripts/creativity/smoke-load-test.sh` | (Opcional) tráfico sintético + umbral de error antes de promover |

Todos los scripts usan `set -euo pipefail` (o `$ErrorActionPreference = "Stop"` en PowerShell),
loguean en `logs/` y devuelven código de salida distinto de cero ante error.

## Documentación

- [docs/arquitectura.md](docs/arquitectura.md): justificación de stack, cuándo usar VM vs
  contenedor, diagrama de componentes y flujo completo del pipeline.
