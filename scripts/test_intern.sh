#!/usr/bin/env bash
# =============================================================================
# End-to-end test OP DE SERVER (ubuntu-te) of op een andere interne host.
#   - Welke processen/containers draaien er?
#   - Luisteren de poorten 5050 en 5555?
#   - Antwoorden beide applicaties (health + hoofdpagina)?
#   - Heeft de server internettoegang (Dynamic NAT/PAT)?
# Gebruik:  ./scripts/test_intern.sh [host]   (standaard 127.0.0.1)
# =============================================================================
set -uo pipefail

HOST="${1:-127.0.0.1}"
OK=0; NOK=0
check() {  # check "omschrijving" commando...
    local omschrijving="$1"; shift
    if "$@" >/dev/null 2>&1; then echo "  [OK]   $omschrijving"; OK=$((OK+1))
    else echo "  [FOUT] $omschrijving"; NOK=$((NOK+1)); fi
}

echo "=== Interne test - $(date '+%d-%m-%Y %H:%M:%S') - host $(hostname) -> $HOST ==="

echo "--- Netwerk / NAT"
check "default gateway 10.123.0.1 bereikbaar" ping -c 2 -W 2 10.123.0.1
check "internet bereikbaar (ping 8.8.8.8 via Dynamic NAT/PAT)" ping -c 2 -W 3 8.8.8.8
check "DNS werkt (github.com)" getent hosts github.com

echo "--- Applicaties"
for poort in 5050 5555; do
    check "poort $poort: /health antwoordt" curl -fsS --max-time 5 "http://$HOST:$poort/health"
    echo "         $(curl -fsS --max-time 5 "http://$HOST:$poort/health" 2>/dev/null || echo '-')"
done
check "flask_app toont de weerpagina" bash -c "curl -fsS --max-time 15 http://$HOST:5050/ | grep -q 'Actueel weer in Brussel'"
check "flask_app_login toont de loginpagina" bash -c "curl -fsSL --max-time 5 http://$HOST:5555/ | grep -qi 'login'"

if [[ "$HOST" == "127.0.0.1" ]]; then
    echo "--- Luisterende poorten"
    ss -ltnp 2>/dev/null | awk 'NR==1 || /:(5050|5555) /'
    if command -v docker >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
        echo "--- Docker-containers"
        sudo -n docker ps --filter "name=flask-app" --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
    fi
    echo "--- venv-processen (systemd)"
    for s in flask_app flask_app_login; do
        if systemctl is-active --quiet "$s" 2>/dev/null; then
            echo "  $s: $(systemctl show -p ActiveState -p MainPID -p NRestarts "$s" | paste -sd' ')"
        fi
    done
    pgrep -af "flask_deploy/venv/bin/python" || echo "  (geen venv-processen)"
fi

echo "=== Resultaat: $OK OK, $NOK FOUT ==="
[[ $NOK -eq 0 ]]
