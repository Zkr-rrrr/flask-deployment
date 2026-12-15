#!/usr/bin/env bash
# =============================================================================
# DEEL 2 - Beide Flask-applicaties deployen als Docker-containers
#   1. venv-versies uit deel 1 stoppen (poorten vrijmaken)
#   2. per applicatie het Docker-image bouwen (tag latest + git-commit)
#   3. de vorige container stoppen en verwijderen
#   4. de nieuwe container starten met port mapping en restart policy
#   5. via /health controleren dat de container antwoordt
# Verwacht dat de repository al opgehaald is (client/deploy.sh doet dat).
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(dirname "$SCRIPT_DIR")}"
BASE_DIR="${BASE_DIR:-$HOME/flask_deploy}"

# map:container:hostpoort:containerpoort
APPS=("flask_app:flask-app:5050:5050" "flask_app_login:flask-app-login:5555:5555")
LOGIN_VOLUME="flask-login-data"

log()  { printf '[DEPLOY-DOCKER] %s\n' "$*"; }
fail() { printf '[DEPLOY-DOCKER][FOUT] %s\n' "$*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 || fail "Docker ontbreekt. Voer eerst scripts/prep_docker.sh uit."
sudo -n true 2>/dev/null || fail "sudo vraagt een wachtwoord. Voer eerst client/setup_ssh.sh uit."
DOCKER="sudo -n docker"

VERSIE="$(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null || date +%Y%m%d%H%M%S)"
log "Broncode: $REPO_DIR ($(git -C "$REPO_DIR" log -1 --format='%h %s' 2>/dev/null || echo 'geen git'))"

# Geheime sleutel voor de Flask-sessies (één keer per server aangemaakt)
mkdir -p "$BASE_DIR"
SECRET_FILE="$BASE_DIR/secret_key"
if [[ ! -s "$SECRET_FILE" ]]; then
    od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$SECRET_FILE"
    chmod 600 "$SECRET_FILE"
fi

# --- 1. venv-versies uit deel 1 stoppen -----------------------------------------
for naam in flask_app flask_app_login; do
    # systemd-service uit deel 1 stoppen en uitschakelen (anders herstart ze en bezet ze de poort)
    if [[ -f "/etc/systemd/system/$naam.service" ]] && systemctl is-enabled --quiet "$naam" 2>/dev/null; then
        log "venv-service $naam stoppen en uitschakelen..."
        sudo -n systemctl disable --now "$naam" >/dev/null 2>&1 || true
    fi
    pidfile="$BASE_DIR/run/$naam.pid"
    if [[ -f "$pidfile" ]]; then
        pid="$(cat "$pidfile" 2>/dev/null || true)"
        if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
            log "venv-versie van $naam stoppen (PID $pid) om de poort vrij te maken..."
            kill "$pid" 2>/dev/null || true
            sleep 2
        fi
        rm -f "$pidfile"
    fi
done

deploy_app() {
    local map="$1" container="$2" hostpoort="$3" cpoort="$4"
    local image="$container"
    [[ -f "$REPO_DIR/$map/Dockerfile" ]] || fail "Dockerfile ontbreekt: $REPO_DIR/$map/Dockerfile"

    # --- 2. Image bouwen ---
    log "$map: image '$image' bouwen (tags latest en $VERSIE)..."
    $DOCKER build --quiet -t "$image:latest" -t "$image:$VERSIE" "$REPO_DIR/$map" >/dev/null

    # --- 3. Vorige container stoppen en verwijderen ---
    if [[ -n "$($DOCKER ps -a -q --filter "name=^${container}$")" ]]; then
        log "$map: vorige container '$container' stoppen en verwijderen..."
        $DOCKER stop "$container" >/dev/null || true
        $DOCKER rm "$container" >/dev/null
    fi

    if [[ -n "$(ss -ltnH "sport = :$hostpoort" 2>/dev/null)" ]]; then
        ss -ltnp "sport = :$hostpoort" >&2 || true
        fail "Poort $hostpoort is bezet door een ander proces."
    fi

    # --- 4. Nieuwe container starten ---
    local extra=()
    if [[ "$map" == "flask_app_login" ]]; then
        # Volume: de SQLite-database met accounts overleeft een nieuwe deployment
        extra+=(-v "$LOGIN_VOLUME:/data")
    fi
    log "$map: container '$container' starten (port mapping $hostpoort:$cpoort)..."
    $DOCKER run -d \
        --name "$container" \
        --restart unless-stopped \
        -p "$hostpoort:$cpoort" \
        -e FLASK_SECRET_KEY="$(cat "$SECRET_FILE")" \
        "${extra[@]}" \
        "$image:latest" >/dev/null

    # --- 5. Controle ---
    for _ in {1..20}; do
        if curl -fsS --max-time 2 "http://127.0.0.1:$hostpoort/health" >/dev/null 2>&1; then
            log "$map: OK -> $(curl -fsS --max-time 2 "http://127.0.0.1:$hostpoort/health")"
            return 0
        fi
        sleep 1
    done
    $DOCKER logs --tail 30 "$container" >&2 || true
    fail "$map antwoordt niet op poort $hostpoort."
}

for entry in "${APPS[@]}"; do
    IFS=: read -r map container hostpoort cpoort <<<"$entry"
    deploy_app "$map" "$container" "$hostpoort" "$cpoort"
done

# Oude, niet meer gebruikte image-lagen opruimen (de schijf van ubuntu-te is klein)
$DOCKER image prune -f >/dev/null || true

log "Deployment voltooid. Actieve containers:"
$DOCKER ps --filter "name=flask-app" --format 'table {{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}'
log "Intern:  http://10.123.0.254:5050  en  http://10.123.0.254:5555"
log "Extern:  http://<extern IP router-1>:50505  en  :55555"
