#!/usr/bin/env bash
# common.sh — funciones compartidas de logging y validación para todos los scripts
# de la Plataforma CI/CD. Se debe importar con: source "$(dirname "$0")/../lib/common.sh"

set -euo pipefail

LOG_DIR="${LOG_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/logs}"
mkdir -p "$LOG_DIR"
LOG_FILE="${LOG_FILE:-$LOG_DIR/$(date +%Y%m%d)-pipeline.log}"

_ts() { date '+%Y-%m-%d %H:%M:%S'; }

log_info()    { echo "[$(_ts)] [INFO]  $*"  | tee -a "$LOG_FILE"; }
log_success() { echo "[$(_ts)] [OK]    $*"  | tee -a "$LOG_FILE"; }
log_warn()    { echo "[$(_ts)] [WARN]  $*"  | tee -a "$LOG_FILE" >&2; }
log_error()   { echo "[$(_ts)] [ERROR] $*"  | tee -a "$LOG_FILE" >&2; }

# fail <mensaje> [código] — loguea el error y termina el script con código != 0.
# Evita que cualquier script "falle en silencio".
fail() {
  local msg="$1"
  local code="${2:-1}"
  log_error "$msg"
  exit "$code"
}

# require_cmd <comando> — valida que un binario requerido exista en el PATH.
require_cmd() {
  command -v "$1" >/dev/null 2>&1 || fail "comando requerido no encontrado: $1" 127
}

# require_env <VAR> [VAR...] — valida que las variables de entorno estén definidas.
require_env() {
  local missing=()
  for var in "$@"; do
    if [[ -z "${!var:-}" ]]; then
      missing+=("$var")
    fi
  done
  if [[ ${#missing[@]} -gt 0 ]]; then
    fail "faltan variables de entorno requeridas: ${missing[*]}"
  fi
}

trap 'log_error "script $0 abortado en la línea $LINENO"' ERR
