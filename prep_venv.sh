#!/usr/bin/env bash
set -Eeuo pipefail

# Voorbereidingsscript voor de Flask-toepassingen op LABVM.
# Verwachte mappenstructuur:
#   repository/
#   ├── requirements.txt
#   ├── prep_venv.sh
#   ├── deploy_venv_apps.sh
#   ├── flask_app/app.py
#   └── flask_app_login/app.py

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="$SCRIPT_DIR/python_env"
REQUIREMENTS_FILE="$SCRIPT_DIR/requirements.txt"

log() {
    echo "[VOORBEREIDING] $*"
}

fail() {
    echo "[FOUT] $*" >&2
    exit 1
}

log "Controle van de vereiste software..."
command -v python3 >/dev/null 2>&1 || fail "Python 3 is niet geïnstalleerd. Installeer eerst python3 en python3-venv."

if ! python3 -m venv --help >/dev/null 2>&1; then
    fail "De Python-module venv ontbreekt. Installeer python3-venv."
fi

[[ -f "$REQUIREMENTS_FILE" ]] || fail "requirements.txt werd niet gevonden in $SCRIPT_DIR."

log "Aanmaken van de toepassingsmappen..."
mkdir -p "$SCRIPT_DIR/flask_app" "$SCRIPT_DIR/flask_app_login"

if [[ ! -x "$VENV_DIR/bin/python" ]]; then
    log "Aanmaken van de virtuele Python-omgeving..."
    python3 -m venv "$VENV_DIR"
else
    log "De virtuele omgeving bestaat al; deze wordt opnieuw gebruikt."
fi

log "Bijwerken van pip..."
"$VENV_DIR/bin/python" -m pip install --upgrade pip

log "Installeren van de pakketten uit requirements.txt..."
"$VENV_DIR/bin/python" -m pip install -r "$REQUIREMENTS_FILE"

log "Controle van de Flask-installatie..."
"$VENV_DIR/bin/python" -c 'import flask, requests; print("Flask:", flask.__version__); print("Requests:", requests.__version__)'

log "De Python-omgeving is klaar."
log "Virtuele omgeving: $VENV_DIR"
