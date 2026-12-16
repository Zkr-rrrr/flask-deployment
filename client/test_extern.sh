#!/usr/bin/env bash
# =============================================================================
# EXTERNE END-TO-END TEST vanaf de Windows-pc (buiten het interne CML-netwerk)
# Pad: pc -> router-1 extern IP (Static PAT) -> ubuntu-te poort -> (container) -> Flask
#   - beide apps via /health en hun hoofdpagina
#   - volledige signup -> login -> dashboard -> logout met flask_app_login
#   - SSH via Static PAT 2222
# Resultaat wordt bewaard in docs/testresultaten/.
# venv:   50505 -> 5050, 55555 -> 5555
# Docker: 50506 -> 5051 (-> container 5050), 55556 -> 5556 (-> container 5555)
# Gebruik:  ./client/test_extern.sh [ROUTER_IP] [venv|docker|alle]   (standaard alle)
# =============================================================================
set -uo pipefail
ARG_ROUTER_IP="${1:-}"
MODUS="${2:-alle}"
source "$(dirname "$0")/common.sh"

LOGFILE="$RESULT_DIR/test_extern_${TIMESTAMP}.log"
exec > >(tee -a "$LOGFILE") 2>&1

OK=0; NOK=0
check() {
    local omschrijving="$1"; shift
    if "$@" >/dev/null 2>&1; then echo "  [OK]   $omschrijving"; OK=$((OK+1))
    else echo "  [FOUT] $omschrijving"; NOK=$((NOK+1)); fi
}

echo "=== Externe test - $(date '+%d-%m-%Y %H:%M:%S') - van $(hostname) naar router-1 $ROUTER_IP ==="

echo "--- Static PAT"
check "SSH  $ROUTER_IP:$SSH_PORT -> 10.123.0.254:22" remote true

test_modus() {  # test_modus naam ext-app server-app ext-login server-login
local naam="$1" ext_app="$2" srv_app="$3" ext_login="$4" srv_login="$5"
local APP="http://$ROUTER_IP:$ext_app" LOGIN="http://$ROUTER_IP:$ext_login"
echo "=== Modus: $naam ==="
check "HTTP $ROUTER_IP:$ext_app -> 10.123.0.254:$srv_app (/health)" curl -fsS --max-time 8 "$APP/health"
echo "         $(curl -fsS --max-time 8 "$APP/health" 2>/dev/null || echo '-')"
check "HTTP $ROUTER_IP:$ext_login -> 10.123.0.254:$srv_login (/health)" curl -fsS --max-time 8 "$LOGIN/health"
echo "         $(curl -fsS --max-time 8 "$LOGIN/health" 2>/dev/null || echo '-')"
check "/health meldt modus '$naam'" bash -c "curl -fsS --max-time 8 '$APP/health' | grep -q '\"mode\":\"$naam\"'"

echo "--- flask_app"
PAGINA="$(curl -fsS --max-time 20 "$APP/" 2>/dev/null || true)"
check "hoofdpagina geladen" grep -q "Flask-applicatie" <<<"$PAGINA"
check "weergegevens opgehaald (server heeft internet via NAT)" grep -q "Temperatuur" <<<"$PAGINA"
echo "         $(grep -o 'versie [0-9][^<]*' <<<"$PAGINA" | head -1 | sed 's/&middot;/-/g')"

echo "--- flask_app_login: signup -> login -> dashboard -> logout"
local JAR; JAR="$(mktemp)"
GEBRUIKER="test_$(date +%H%M%S)"
WW="Test-$(od -An -tx1 -N6 /dev/urandom | tr -d ' \n')"
check "signup-pagina" bash -c "curl -fsS --max-time 8 '$LOGIN/signup' | grep -qi 'signup\|registr\|account'"
check "account '$GEBRUIKER' aanmaken" bash -c "curl -fsS --max-time 8 -c '$JAR' -b '$JAR' -L \
    --data-urlencode username='$GEBRUIKER' --data-urlencode password='$WW' --data-urlencode confirm_password='$WW' \
    '$LOGIN/signup' | grep -q 'Account aangemaakt'"
check "inloggen en dashboard tonen" bash -c "curl -fsS --max-time 8 -c '$JAR' -b '$JAR' -L \
    --data-urlencode username='$GEBRUIKER' --data-urlencode password='$WW' \
    '$LOGIN/login' | grep -q 'Welkom, $GEBRUIKER'"
check "foutief wachtwoord wordt geweigerd" bash -c "curl -fsS --max-time 8 -L \
    --data-urlencode username='$GEBRUIKER' --data-urlencode password='fout-wachtwoord' \
    '$LOGIN/login' | grep -q 'Ongeldige'"
check "uitloggen" bash -c "curl -fsS --max-time 8 -c '$JAR' -b '$JAR' -L '$LOGIN/logout' | grep -q 'uitgelogd'"
rm -f "$JAR"
echo "Openen in de browser ($naam):  $APP   en   $LOGIN"
}

[[ "$MODUS" == "venv"   || "$MODUS" == "alle" ]] && test_modus venv   "$EXT_PORT_APP"        5050 "$EXT_PORT_LOGIN"        5555
[[ "$MODUS" == "docker" || "$MODUS" == "alle" ]] && test_modus docker "$EXT_PORT_APP_DOCKER" 5051 "$EXT_PORT_LOGIN_DOCKER" 5556

echo "=== Resultaat: $OK OK, $NOK FOUT ==="
[[ $NOK -eq 0 ]]
