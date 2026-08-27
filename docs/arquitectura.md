# Arquitectura — Plataforma CI/CD on-premise con stack open source

## 1. Contexto y objetivos

La empresa quiere dejar de depender de proveedores cloud para el ciclo de vida de sus
aplicaciones internas. Esta plataforma cubre cuatro necesidades:

1. Despliegue controlado de servicios y brokers internos.
2. Monitoreo de disponibilidad y estado de cada servicio.
3. CI/CD activado por cambios en Git (push / merge request).
4. Orquestación de despliegues seguros: validaciones, rollback automático y notificaciones.

Los equipos pueden automatizar tareas repetitivas con scripts propios (Bash/Shell/PowerShell)
y, además de contenedores, pueden aislar aplicaciones completas en máquinas virtuales cuando
el caso lo requiera (compliance, dependencias de SO, drivers, o servicios que no toleran
compartir kernel con otras cargas).

## 2. Stack elegido y justificación

| Capa | Elección | Por qué |
|---|---|---|
| Contenedores | **Docker** | Estándar de facto, mejor documentación/tooling, compatible con Harbor, Trivy, Compose y Helm sin fricción. |
| Virtualización | **VirtualBox/KVM + Vagrant + cloud-init** | Open source, scriptable desde Bash y PowerShell, no depende de un hipervisor propietario. Vagrant da un `Vagrantfile` declarativo y reproducible; cloud-init permite el mismo aprovisionamiento en KVM/Proxmox reales sin Vagrant. |
| Registro de contenedores | **Harbor** (o Docker Registry privado como fallback liviano) | Escaneo de vulnerabilidades integrado (Trivy embebido), control de acceso por proyecto, replicación. |
| Registro de templates de VM | Almacenamiento centralizado de `.box` / `.qcow2` en el mismo storage que Harbor (NFS/MinIO) | Evita duplicar infraestructura de almacenamiento; versiona templates igual que imágenes. |
| CI/CD | **GitLab CE + Runners** | Integración nativa Git → pipeline (sin webhooks externos), permisos y roles por proyecto, Container Registry integrado, sintaxis `.gitlab-ci.yml` declarativa. |
| Orquestación de despliegue | Docker Compose (staging/producción) + Helm chart de referencia | El tamaño real del proyecto no justifica un clúster Kubernetes completo; Compose cubre el caso de uso y el chart Helm queda documentado como ruta de escalado natural. |
| Monitoreo | **Prometheus + Grafana + Node Exporter + Alertmanager** | Estándar open source para métricas de infraestructura y aplicación, alerta nativa, dashboards versionables como código. |
| Logging | **Loki + Grafana (Promtail)** | Mismo stack de visualización que las métricas (Grafana), footprint más liviano que ELK para este alcance. |
| Seguridad | **Trivy** (contenedores) + **ClamAV** (VMs) | Ambos open source, integrables como stage de pipeline o script de validación pre-deploy. |

### Alternativas consideradas y descartadas

- **Jenkins**: más flexible en plugins, pero requiere más mantenimiento operativo (no tiene
  Git + CI + registry integrados como GitLab CE) para el tamaño de este proyecto.
- **Argo CD / GitOps**: ideal si ya existiera un clúster Kubernetes, pero introduce esa
  dependencia solo para este proyecto. Queda documentado como camino de evolución en la
  sección 7.

## 3. Cuándo usar contenedor y cuándo VM

| Criterio | Contenedor (Docker) | VM (VirtualBox/KVM) |
|---|---|---|
| Aislamiento | Comparte kernel del host | Aislamiento fuerte, kernel propio |
| Servicios sin estado, stateless, escalado horizontal | ✅ Preferido | — |
| Requiere un SO/kernel específico o módulos de kernel propios | — | ✅ Preferido |
| Compliance que exige aislamiento a nivel hipervisor | — | ✅ Preferido |
| Brokers de mensajería (Redis, RabbitMQ) en desarrollo/staging | ✅ Preferido | — |
| Legacy o software que asume una máquina completa (systemd, múltiples daemons) | — | ✅ Preferido |
| Tiempo de arranque y densidad por host | Segundos, alta densidad | Minutos, baja densidad |
| Rollback | Reemplazo de imagen (rápido) | Restauración de snapshot (más lento, más robusto) |

Regla general usada en este proyecto: **contenedor por defecto**; se pasa a VM solo cuando el
servicio lo declara explícitamente (variable `DEPLOY_TARGET=vm` en el pipeline, ver sección 5).

## 4. Diagrama de componentes

```mermaid
flowchart LR
    subgraph Dev["Desarrollador"]
        A[git push / merge request]
    end

    subgraph GitLab["GitLab CE"]
        B[Repositorio]
        C[GitLab Runner]
        B --> C
    end

    subgraph Build["Build & Seguridad"]
        D[Build imagen Docker]
        E[Trivy scan]
        F[Aprovisionar VM<br/>cloud-init / Vagrant]
        G[ClamAV scan]
    end

    subgraph Registry["Registros"]
        H[(Harbor / Docker Registry)]
        I[(Storage de templates VM)]
    end

    subgraph Runtime["Entornos"]
        J[Staging]
        K[Producción]
    end

    subgraph Obs["Observabilidad"]
        L[Prometheus + Node Exporter]
        M[Grafana]
        N[Alertmanager]
        O[Loki + Promtail]
    end

    A --> B
    C --> D
    C --> F
    D --> E --> H
    F --> G --> I
    H --> J
    I --> J
    J -- validación OK --> K
    J -- validación falla --> P[Rollback automático]
    K --> L
    J --> L
    L --> M
    L --> N --> Q[Notificaciones: email/Slack/Webhook]
    K --> O --> M
```

## 5. Flujo de pipeline esperado

1. **Push/MR** → dispara el pipeline en GitLab CE.
2. **Validate + Test**: lint y tests unitarios de la aplicación.
3. **Build**:
   - Si `DEPLOY_TARGET=container` (default) → `scripts/build/build-image.sh` construye y
     pushea la imagen a Harbor.
   - Si `DEPLOY_TARGET=vm` → `scripts/deploy/provision-vm.sh` (o `.ps1` en runners Windows)
     aprovisiona la VM con `cloud-init`/Vagrant a partir del template versionado.
4. **Security scan**: Trivy sobre la imagen (o ClamAV sobre el filesystem de la VM).
5. **Deploy a staging**: `scripts/deploy/deploy-container.sh staging` (o el script de VM).
6. **Verificación**: health-check HTTP + métricas mínimas antes de promover.
7. **Promoción a producción**: solo si el paso anterior fue exitoso y (para producción) con
   aprobación manual (`when: manual` en GitLab CI), simulando un gate de control de cambios.
8. **Fallo en cualquier etapa posterior al build** → rollback automático:
   - Contenedores: redeploy de la imagen previa (`scripts/rollback/rollback-container.sh`).
   - VM: restauración de snapshot (`scripts/rollback/rollback-vm.sh`).
9. **Notificaciones**: Alertmanager y el propio pipeline (job `notify`) informan el resultado.

## 6. Seguridad y buenas prácticas

- Todos los scripts usan `set -euo pipefail` (Bash) o `$ErrorActionPreference = "Stop"`
  (PowerShell), registran en `logs/` y devuelven código de salida distinto de cero ante error
  — nunca fallan en silencio.
- Roles y permisos: en GitLab CE se usan **Protected Branches** (solo `main` puede desplegar a
  producción) y **Protected Environments** (`production` requiere rol Maintainer).
- Gestión de secretos: variables de CI marcadas como *protected* y *masked* (credenciales de
  registry, tokens de notificación); nunca se versionan en el repo.
- Escaneo de vulnerabilidades: Trivy como *gate* del pipeline (falla el build si hay
  vulnerabilidades `CRITICAL`), ClamAV como validación previa al arranque de servicios en VM.
- Backups: `scripts/backup/backup-restore.sh` toma snapshot/backup antes de cada despliegue a
  producción, referenciado por el job de rollback.

## 7. Evolución futura

- Migrar `deploy/docker-compose.*.yml` a Kubernetes + Helm cuando la carga lo justifique, y
  adoptar Argo CD para GitOps declarativo (el chart Helm de referencia ya está en
  `deploy/helm/`).
- Sumar ELK como alternativa a Loki si se necesita búsqueda full-text más avanzada sobre logs.
- Multi-runner GitLab con *runner tags* (`docker`, `vm`) para paralelizar builds de contenedor
  y aprovisionamiento de VM.
