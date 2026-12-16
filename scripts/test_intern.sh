#!/usr/bin/env bash
# =============================================================================
# End-to-end test OP DE SERVER (ubuntu-te) of op een andere interne host.
#   - Welke processen/containers draaien er?
#   - Luisteren de poorten? venv: 5050/5555 · Docker: 5051/5556
#   - Antwoorden beide applicaties (health + hoofdpagina), in elke modus?
#   - Heeft de server internettoegang (Dynamic NAT/PAT)?
# Gebruik:  ./scripts/test_intern.sh [host] [venv|docker|alle]   (standaard 127.0.0.1 alle)
# =============================================================================
set -uo pipefail

HOST="${1:-127.0.0.1}"
MODUS="${2:-alle}"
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

test_modus() {  # test_modus naam app-poort login-poort
    local naam="$1" app="$2" login="$3"
    echo "--- Applicaties ($naam: flask_app $app, flask_app_login $login)"
    for poort in "$app" "$login"; do
        check "poort $poort: /health antwoordt" curl -fsS --max-time 5 "http://$HOST:$poort/health"
        echo "         $(curl -fsS --max-time 5 "http://$HOST:$poort/health" 2>/dev/null || echo '-')"
    done
    check "flask_app ($naam) toont de weerpagina" bash -c "curl -fsS --max-time 15 http://$HOST:$app/ | grep -q 'Actueel weer in Brussel'"
    check "flask_app_login ($naam) toont de loginpagina" bash -c "curl -fsSL --max-time 5 http://$HOST:$login/ | grep -qi 'login'"
}
[[ "$MODUS" == "venv"   || "$MODUS" == "alle" ]] && test_modus venv   5050 5555
[[ "$MODUS" == "docker" || "$MODUS" == "alle" ]] && test_modus docker 5051 5556

if [[ "$HOST" == "127.0.0.1" ]]; then
    echo "--- Luisterende poorten"
    ss -ltnp 2>/dev/null | awk 'NR==1 || /:(5050|5051|5555|5556) /'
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
