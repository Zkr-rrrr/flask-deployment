#!/usr/bin/env bash
# =============================================================================
# Jenkins installeren OP DE SERVER (ubuntu-te), als Docker-container.
#   - bouwt het image flask-jenkins uit jenkins/Dockerfile (Jenkins + Docker-client + Python)
#   - start de container "jenkins" met --restart unless-stopped
#   - webinterface: serverpoort 8080 -> container 8080
#     router-1 heeft Static PAT  <router-IP>:8080 -> 10.123.0.254:8080
#     => vanaf de pc:  http://<router-IP>:8080
#   - Jenkins gebruikt de Docker van de server via /var/run/docker.sock
#   - de pipeline-job "flask-deployment" wordt automatisch aangemaakt (init.groovy.d)
# Gebruik (op de server):  bash ~/flask_deploy/repo/scripts/install_jenkins.sh
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(dirname "$SCRIPT_DIR")}"
BASE_DIR="${BASE_DIR:-$HOME/flask_deploy}"
REPO_URL="${REPO_URL:-$(git -C "$REPO_DIR" remote get-url origin 2>/dev/null || echo https://github.com/Zkr-rrrr/flask-deployment.git)}"
HOSTPOORT="${JENKINS_PORT:-8080}"
DOCKER="sudo -n docker"

log()  { printf '[JENKINS] %s\n' "$*"; }
fail() { printf '[JENKINS][FOUT] %s\n' "$*" >&2; exit 1; }

command -v docker >/dev/null 2>&1 || fail "Docker ontbreekt. Voer eerst scripts/prep_docker.sh uit."
sudo -n true 2>/dev/null || fail "sudo vraagt een wachtwoord. Voer eerst client/setup_ssh.sh uit."

# Geheime sleutel voor de Flask-sessies (zelfde als deel 1 en 2), als env-file voor Jenkins
mkdir -p "$BASE_DIR"
if [[ ! -s "$BASE_DIR/secret_key" ]]; then
    od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$BASE_DIR/secret_key"
    chmod 600 "$BASE_DIR/secret_key"
fi
printf 'FLASK_SECRET_KEY=%s\n' "$(cat "$BASE_DIR/secret_key")" > "$BASE_DIR/flask.env"
chmod 600 "$BASE_DIR/flask.env"

DOCKER_GID="$(getent group docker | cut -d: -f3)"
[[ -n "$DOCKER_GID" ]] || fail "Groep docker niet gevonden."

log "Image flask-jenkins bouwen (eerste keer enkele minuten)..."
$DOCKER build -t flask-jenkins:latest "$REPO_DIR/jenkins"

if [[ -n "$($DOCKER ps -aq --filter name=^jenkins$)" ]]; then
    log "Vorige Jenkins-container vervangen (gegevens blijven in volume jenkins_home)..."
    $DOCKER rm -f jenkins >/dev/null
fi

log "Jenkins starten: serverpoort $HOSTPOORT -> container 8080"
$DOCKER run -d --name jenkins --restart unless-stopped \
    -p "$HOSTPOORT:8080" \
    -v jenkins_home:/var/jenkins_home \
    -v /var/run/docker.sock:/var/run/docker.sock \
    --group-add "$DOCKER_GID" \
    --add-host host.docker.internal:host-gateway \
    -v "$BASE_DIR/flask.env:/run/flask.env:ro" \
    -e REPO_URL="$REPO_URL" \
    -e JAVA_OPTS="-Xmx512m" \
    flask-jenkins:latest >/dev/null

log "Wachten tot de webinterface antwoordt (kan 1-2 minuten duren)..."
for _ in $(seq 1 120); do
    code="$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$HOSTPOORT/login" || true)"
    [[ "$code" == "200" || "$code" == "403" ]] && break
    sleep 2
done
[[ "$code" == "200" || "$code" == "403" ]] || { $DOCKER logs --tail 30 jenkins >&2; fail "Jenkins antwoordt niet."; }

log "Jenkins draait: $($DOCKER ps --filter name=^jenkins$ --format '{{.Status}} {{.Ports}}')"
log "Webinterface:  http://<router-IP>:8080   (intern: http://10.123.0.254:$HOSTPOORT)"
log "Eerste keer: initieel admin-wachtwoord tonen met:"
log "  sudo docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword"
