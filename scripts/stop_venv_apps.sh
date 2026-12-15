#!/usr/bin/env bash
# DEEL 1 - Stopt de Flask-applicaties die met deploy_venv_apps.sh gestart werden.
# Een gewone kill herstart automatisch (systemd Restart=always); dit script
# stopt de services echt en schakelt de autostart uit.
set -Eeuo pipefail

RUN_DIR="${BASE_DIR:-$HOME/flask_deploy}/run"

for naam in flask_app flask_app_login; do
    if systemctl list-unit-files "$naam.service" >/dev/null 2>&1 && [[ -f "/etc/systemd/system/$naam.service" ]]; then
        sudo -n systemctl disable --now "$naam" && echo "[STOP] $naam: service gestopt en uitgeschakeld"
    fi
    pidfile="$RUN_DIR/$naam.pid"
    if [[ -f "$pidfile" ]] && pid="$(cat "$pidfile")" && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" && echo "[STOP] $naam gestopt (PID $pid)"
    fi
    rm -f "$pidfile"
done
