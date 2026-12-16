#!/usr/bin/env bash
# =============================================================================
# GEAUTOMATISEERDE DEPLOYMENT vanaf de Windows-pc (Git Bash) naar ubuntu-te in CML
#
#   ./client/deploy.sh venv   [ROUTER_IP]   -> DEEL 1: Python venv
#       1. laatste versie ophalen uit GitHub (git clone / fetch + reset)
#       2. prep-script uitvoeren            (scripts/prep_venv.sh)
#       3. unit tests (unittest)            (scripts/unit_tests.sh)  -> stopt bij een fout
#       4. beide apps starten in de venv     (scripts/deploy_venv_apps.sh)
#
#   ./client/deploy.sh docker [ROUTER_IP]   -> DEEL 2: Docker (draait NAAST venv: hostpoorten 5051/5556)
#       1. prep-script uitvoeren            (scripts/prep_docker.sh)
#       2. laatste versie ophalen uit GitHub
#       3. unit tests (unittest)            (scripts/unit_tests.sh)  -> stopt bij een fout
#       4. images bouwen, oude containers stoppen/verwijderen, nieuwe starten
#                                            (scripts/deploy_docker_apps.sh)
#
# Tot slot worden beide apps extern getest (client/test_extern.sh).
# Alle uitvoer wordt bewaard in docs/testresultaten/.
# Vereist: één keer client/setup_ssh.sh uitgevoerd.
# =============================================================================
set -Eeuo pipefail
MODE="${1:-}"
ARG_ROUTER_IP="${2:-}"
[[ "$MODE" == "venv" || "$MODE" == "docker" ]] || { echo "Gebruik: $0 venv|docker [ROUTER_IP]" >&2; exit 1; }
source "$(dirname "$0")/common.sh"

LOGFILE="$RESULT_DIR/deploy_${MODE}_${TIMESTAMP}.log"
exec > >(tee -a "$LOGFILE") 2>&1
START=$SECONDS

echo "Deployment ($MODE) gestart op $(date '+%d-%m-%Y %H:%M:%S') vanaf $(hostname)"
echo "Doel: $TARGET:$SSH_PORT  (router-1 Static PAT -> 10.123.0.254:22)"
echo "Repo: $REPO_URL ($REPO_BRANCH)"

stap "0. Verbinding met ubuntu-te controleren"
remote 'echo "    verbonden met $(hostname) ($(hostname -I | cut -d" " -f1)) - $(. /etc/os-release; echo $PRETTY_NAME)"' \
    || fout "Geen SSH zonder wachtwoord. Voer eerst ./client/setup_ssh.sh $ROUTER_IP uit."
remote "sudo -n true" || fout "sudo vraagt een wachtwoord. Voer eerst ./client/setup_ssh.sh uit."

# Laatste versie uit GitHub ophalen op de server (clone of fetch + reset)
ophalen() {
    stap "Laatste versie ophalen uit GitHub"
    remote bash -s -- "$REPO_URL" "$REPO_BRANCH" <<'REMOTE'
set -euo pipefail
REPO_URL="$1"; BRANCH="$2"
BASE="$HOME/flask_deploy"; REPO="$BASE/repo"
if ! command -v git >/dev/null 2>&1; then
    sudo -n apt-get update -qq && sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq git
fi
mkdir -p "$BASE"
if [ -d "$REPO/.git" ]; then
    git -C "$REPO" remote set-url origin "$REPO_URL"
    git -C "$REPO" fetch --quiet --prune origin "$BRANCH"
    git -C "$REPO" reset --quiet --hard "origin/$BRANCH"
    git -C "$REPO" clean -fdq
    echo "    repository bijgewerkt: $REPO"
else
    rm -rf "$REPO"
    git clone --quiet --branch "$BRANCH" "$REPO_URL" "$REPO"
    echo "    repository gekloond: $REPO"
fi
echo "    versie: $(git -C "$REPO" log -1 --format='%h - %s (%cd)' --date=format:'%d-%m-%Y %H:%M')"
REMOTE
}

if [[ "$MODE" == "venv" ]]; then
    ophalen
    stap "Prep-script uitvoeren (venv)"
    remote "bash ~/flask_deploy/repo/scripts/prep_venv.sh"
    stap "Unit tests (unittest) - bij een fout stopt de deployment"
    remote "bash ~/flask_deploy/repo/scripts/unit_tests.sh"
    stap "Beide applicaties starten in de venv"
    remote "bash ~/flask_deploy/repo/scripts/deploy_venv_apps.sh"
else
    stap "Prep-script uitvoeren (Docker)"
    # Lokaal script via SSH uitvoeren (CR's verwijderen voor het geval Windows CRLF gebruikte)
    tr -d '\r' < "$REPO_ROOT/scripts/prep_docker.sh" | remote "bash -s"
    ophalen
    stap "Unit tests (unittest) - bij een fout stopt de deployment"
    remote "bash ~/flask_deploy/repo/scripts/unit_tests.sh"
    stap "Images bouwen en containers vervangen"
    remote "bash ~/flask_deploy/repo/scripts/deploy_docker_apps.sh"
fi

stap "Interne test op de server"
remote "bash ~/flask_deploy/repo/scripts/test_intern.sh 127.0.0.1 $MODE" || true

stap "Externe test vanaf deze pc"
"$CLIENT_DIR/test_extern.sh" "$ROUTER_IP" "$MODE" || true

stap "Klaar in $((SECONDS - START)) s"
if [[ "$MODE" == "venv" ]]; then
    info "flask_app (venv):       http://$ROUTER_IP:$EXT_PORT_APP"
    info "flask_app_login (venv): http://$ROUTER_IP:$EXT_PORT_LOGIN"
else
    info "flask_app (docker):       http://$ROUTER_IP:$EXT_PORT_APP_DOCKER"
    info "flask_app_login (docker): http://$ROUTER_IP:$EXT_PORT_LOGIN_DOCKER"
fi
info "Log: $LOGFILE"
