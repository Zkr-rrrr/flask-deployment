#!/usr/bin/env bash
# DEEL 1 - Stopt de Flask-applicaties die met deploy_venv_apps.sh gestart werden.
set -Eeuo pipefail

RUN_DIR="${BASE_DIR:-$HOME/flask_deploy}/run"

for naam in flask_app flask_app_login; do
    pidfile="$RUN_DIR/$naam.pid"
    if [[ -f "$pidfile" ]] && pid="$(cat "$pidfile")" && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" && echo "[STOP] $naam gestopt (PID $pid)"
    else
        echo "[STOP] $naam draaide niet"
    fi
    rm -f "$pidfile"
done
