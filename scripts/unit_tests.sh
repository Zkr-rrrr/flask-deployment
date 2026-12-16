#!/usr/bin/env bash
# =============================================================================
# UNIT TESTS (unittest) uitvoeren OP DE SERVER, vóór een nieuwe deployment.
#   - test de code van flask_app en flask_app_login met de Flask test client
#   - geen echte server, geen internet, een tijdelijke database
# Mislukt er één test, dan geeft dit script exit-code 1 en stopt client/deploy.sh
# (set -e): de oude versie blijft dan gewoon draaien.  => het "CI"-deel van CI/CD
#
# Python met Flask:
#   1. de venv uit deel 1 (~/flask_deploy/venv), of anders
#   2. een tijdelijke container (python:3.12-slim) die na de test verdwijnt (--rm)
# Gebruik:  bash scripts/unit_tests.sh
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(dirname "$SCRIPT_DIR")}"
VENV_PY="${VENV_PY:-$HOME/flask_deploy/venv/bin/python}"
export PYTHONDONTWRITEBYTECODE=1

log() { printf '[UNIT-TESTS] %s\n' "$*"; }

cd "$REPO_DIR"
log "Broncode: $(git log -1 --format='%h %s' 2>/dev/null || echo "$REPO_DIR")"

if [[ -x "$VENV_PY" ]] && "$VENV_PY" -c 'import flask, requests' >/dev/null 2>&1; then
    log "Python uit de venv: $VENV_PY"
    "$VENV_PY" -m unittest discover -s tests -v
elif command -v docker >/dev/null 2>&1; then
    log "Geen venv: tests in een tijdelijke container (python:3.12-slim, --rm)"
    sudo -n docker run --rm -v "$REPO_DIR":/repo:ro -w /repo -e PYTHONDONTWRITEBYTECODE=1 \
        python:3.12-slim sh -c \
        "pip install --quiet --root-user-action=ignore -r requirements.txt && python -m unittest discover -s tests -v"
else
    log "FOUT: geen Python met Flask en geen Docker gevonden."
    exit 1
fi
log "Alle unit tests geslaagd."
