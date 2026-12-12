#!/usr/bin/env bash
# Instalador de ChumoGH-copy para VPS.
# No contiene credenciales. Requiere acceso SSH de solo lectura al repositorio privado.
set -Eeuo pipefail

REPO="${CHUMOGH_REPO:-git@github.com:decodezsniff-art/ChumoGH-copy.git}"
INSTALL_DIR="${CHUMOGH_DIR:-/opt/ChumoGH-copy}"
DEPLOY_KEY="${CHUMOGH_DEPLOY_KEY:-}"
ASSUME_YES=0
SKIP_SETUP=0

usage() {
  cat <<'EOF'
Uso:
  sudo ./install-vps.sh [opciones]

Opciones:
  --repo URL       Repositorio Git SSH (por defecto, ChumoGH-copy)
  --dir RUTA       Directorio de instalación (por defecto, /opt/ChumoGH-copy)
  --key RUTA       Clave SSH de solo lectura para GitHub
  --yes            No pedir confirmación antes de ejecutar setup
  --skip-setup     Solo clonar/actualizar y validar; no ejecutar setup
  -h, --help       Mostrar esta ayuda

Variables equivalentes:
  CHUMOGH_REPO, CHUMOGH_DIR, CHUMOGH_DEPLOY_KEY

Ejemplo:
  sudo ./install-vps.sh --key /root/.ssh/chumogh_deploy
EOF
}

log() { printf '\n[+] %s\n' "$*"; }
warn() { printf '\n[!] %s\n' "$*" >&2; }
die() { printf '\n[ERROR] %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) [[ $# -ge 2 ]] || die "Falta el valor de --repo"; REPO="$2"; shift 2 ;;
    --dir) [[ $# -ge 2 ]] || die "Falta el valor de --dir"; INSTALL_DIR="$2"; shift 2 ;;
    --key) [[ $# -ge 2 ]] || die "Falta el valor de --key"; DEPLOY_KEY="$2"; shift 2 ;;
    --yes) ASSUME_YES=1; shift ;;
    --skip-setup) SKIP_SETUP=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) die "Opción desconocida: $1" ;;
  esac
done

[[ "$(id -u)" -eq 0 ]] || die "Ejecuta este instalador como root o con sudo."
[[ "$INSTALL_DIR" = /* ]] || die "La ruta de instalación debe ser absoluta."
[[ "$REPO" != *"karl1999x/ChumoGH"* ]] || die "El repositorio original no está permitido. Usa ChumoGH-copy."

export DEBIAN_FRONTEND=noninteractive
log "Instalando dependencias mínimas de clonación"
apt-get update -y
apt-get install -y git ca-certificates openssh-client

if [[ -n "$DEPLOY_KEY" ]]; then
  [[ -r "$DEPLOY_KEY" ]] || die "No se puede leer la clave SSH: $DEPLOY_KEY"
  chmod 600 "$DEPLOY_KEY"
  export GIT_SSH_COMMAND="ssh -i $DEPLOY_KEY -o IdentitiesOnly=yes -o StrictHostKeyChecking=accept-new"
else
  export GIT_SSH_COMMAND="ssh -o StrictHostKeyChecking=accept-new"
fi

mkdir -p "$(dirname "$INSTALL_DIR")"
if [[ -d "$INSTALL_DIR/.git" ]]; then
  log "Actualizando instalación existente en $INSTALL_DIR"
  git -C "$INSTALL_DIR" remote set-url origin "$REPO"
  git -C "$INSTALL_DIR" fetch --prune origin main
  git -C "$INSTALL_DIR" checkout --force main
  git -C "$INSTALL_DIR" reset --hard origin/main
else
  [[ ! -e "$INSTALL_DIR" ]] || die "La ruta existe y no es un repositorio Git: $INSTALL_DIR"
  log "Clonando $REPO en $INSTALL_DIR"
  git clone --branch main --single-branch "$REPO" "$INSTALL_DIR"
fi

cd "$INSTALL_DIR"
EXPECTED_OWNER='decodezsniff-art/ChumoGH-copy'
REMOTE_URL="$(git remote get-url origin)"
[[ "$REMOTE_URL" == *"decodezsniff-art/ChumoGH-copy"* ]] || die "El remoto no pertenece a $EXPECTED_OWNER: $REMOTE_URL"

if grep -aRIlF 'karl1999x/ChumoGH' . --exclude-dir=.git | grep -q .; then
  warn "Se detectó una referencia al repositorio original. No se ejecutará nada."
  grep -aRIlF 'karl1999x/ChumoGH' . --exclude-dir=.git >&2 || true
  exit 1
fi

log "Validando sintaxis de scripts principales"
for script in setup pack_new styles/msg; do
  [[ -f "$script" ]] || die "Falta el archivo requerido: $script"
  bash -n "$script" || die "Sintaxis inválida en $script"
done

COMMIT="$(git rev-parse HEAD)"
printf '\nRepositorio validado:\n  Ruta:   %s\n  Remoto: %s\n  Commit: %s\n' "$INSTALL_DIR" "$REMOTE_URL" "$COMMIT"

if [[ "$SKIP_SETUP" -eq 1 ]]; then
  log "Validación terminada; --skip-setup impidió ejecutar el instalador principal."
  exit 0
fi

cat <<'WARNING'

ADVERTENCIA: el instalador principal puede modificar el firewall, SSH, cron,
paquetes y servicios del VPS. Usa una máquina desechable o una instantánea.
WARNING

if [[ "$ASSUME_YES" -ne 1 ]]; then
  read -r -p "¿Ejecutar ahora ./setup --ADMcgh? [y/N] " answer
  [[ "$answer" =~ ^([yY][eE][sS]|[yY])$ ]] || {
    log "Cancelado. El repositorio quedó clonado y validado, pero setup no se ejecutó."
    exit 0
  }
fi

chmod 700 setup
log "Ejecutando el instalador principal"
exec bash ./setup --ADMcgh
