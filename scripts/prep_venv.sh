#!/usr/bin/env bash
# =============================================================================
# DEEL 1 - Preparation script (Python venv)
# Bereidt de Linux-server (ubuntu-te in CML, of LABVM) voor op het uitvoeren
# van flask_app en flask_app_login in een Python virtual environment:
#   1. vereiste Linux-pakketten controleren/installeren
#   2. de nodige folders aanmaken
#   3. een venv aanmaken (buiten de Git-repository)
#   4. Flask en de overige dependencies installeren uit requirements.txt
#   5. de installatie controleren
# Het script is idempotent: het mag meerdere keren na elkaar uitgevoerd worden.
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(dirname "$SCRIPT_DIR")}"
BASE_DIR="${BASE_DIR:-$HOME/flask_deploy}"
VENV_DIR="${VENV_DIR:-$BASE_DIR/venv}"
LOG_DIR="$BASE_DIR/logs"
RUN_DIR="$BASE_DIR/run"
DATA_DIR="$BASE_DIR/data"
REQUIREMENTS="$REPO_DIR/requirements.txt"

log()  { printf '[PREP-VENV] %s\n' "$*"; }
fail() { printf '[PREP-VENV][FOUT] %s\n' "$*" >&2; exit 1; }
trap 'fail "Onverwachte fout op regel $LINENO."' ERR

# --- 1. Vereiste pakketten -----------------------------------------------------
log "Controle van de vereiste Linux-pakketten..."
ontbrekend=()
command -v git     >/dev/null 2>&1 || ontbrekend+=(git)
command -v curl    >/dev/null 2>&1 || ontbrekend+=(curl)
command -v python3 >/dev/null 2>&1 || ontbrekend+=(python3)
command -v sqlite3 >/dev/null 2>&1 || ontbrekend+=(sqlite3)   # om login.db te bekijken
if command -v python3 >/dev/null 2>&1; then
    # python3-venv ontbreekt vaak op Ubuntu: ensurepip is dan niet beschikbaar.
    python3 -c 'import ensurepip, venv' >/dev/null 2>&1 || ontbrekend+=(python3-venv python3-pip)
else
    ontbrekend+=(python3-venv python3-pip)
fi

if ((${#ontbrekend[@]})); then
    log "Installeren: ${ontbrekend[*]}"
    sudo -n true 2>/dev/null || fail "sudo vraagt een wachtwoord. Voer eerst client/setup_ssh.sh uit (of sudo handmatig)."
    # Lock::Timeout: wachten als unattended-upgrades (na een reboot) apt nog bezet houdt
    sudo -n apt-get -o DPkg::Lock::Timeout=600 update -qq
    sudo -n env DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y -qq "${ontbrekend[@]}"
    sudo -n apt-get clean   # kleine root-schijf: gedownloade .deb-bestanden opruimen
else
    log "Alle pakketten zijn aanwezig."
fi
log "$(git --version) | $(python3 --version)"

# --- 2. Folders ----------------------------------------------------------------
log "Folders aanmaken in $BASE_DIR ..."
mkdir -p "$BASE_DIR" "$LOG_DIR" "$RUN_DIR" "$DATA_DIR"

# --- 3. Virtual environment ----------------------------------------------------
if [[ -x "$VENV_DIR/bin/python" ]]; then
    log "Virtual environment bestaat al: $VENV_DIR (wordt hergebruikt)"
else
    log "Virtual environment aanmaken: $VENV_DIR"
    python3 -m venv "$VENV_DIR"
fi

# --- 4. Dependencies -------------------------------------------------------------
log "pip bijwerken..."
"$VENV_DIR/bin/python" -m pip install --quiet --upgrade pip

if [[ -f "$REQUIREMENTS" ]]; then
    log "Dependencies installeren uit $REQUIREMENTS ..."
    "$VENV_DIR/bin/python" -m pip install --quiet -r "$REQUIREMENTS"
else
    log "Geen requirements.txt gevonden in $REPO_DIR; Flask en requests worden rechtstreeks geïnstalleerd."
    "$VENV_DIR/bin/python" -m pip install --quiet flask requests
fi

# --- 5. Controle -----------------------------------------------------------------
log "Controle van de installatie..."
"$VENV_DIR/bin/python" - <<'PY'
import sys, flask, requests
from importlib.metadata import version
print(f"[PREP-VENV]   Python   {sys.version.split()[0]}  ({sys.prefix})")
print(f"[PREP-VENV]   Flask    {version('flask')}")
print(f"[PREP-VENV]   requests {version('requests')}")
PY

log "Klaar. Venv: $VENV_DIR | logs: $LOG_DIR | PID-bestanden: $RUN_DIR | data: $DATA_DIR"
