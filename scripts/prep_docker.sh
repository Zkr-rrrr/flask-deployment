#!/usr/bin/env bash
# =============================================================================
# DEEL 2 - Preparation script (Docker)
# Bereidt de Linux-server (ubuntu-te in CML) voor op Docker-containers:
#   1. de nodige folders aanmaken
#   2. git/curl en Docker installeren indien nodig
#   3. de Docker-service activeren (enable) en starten
#   4. de werking van Docker controleren (docker info + hello-world)
# Dit script heeft geen andere bestanden nodig: client/deploy.sh stuurt het
# via SSH naar de server (ssh ... bash -s < scripts/prep_docker.sh).
# Idempotent: mag meerdere keren uitgevoerd worden.
# =============================================================================
set -Eeuo pipefail

BASE_DIR="${BASE_DIR:-$HOME/flask_deploy}"

log()  { printf '[PREP-DOCKER] %s\n' "$*"; }
fail() { printf '[PREP-DOCKER][FOUT] %s\n' "$*" >&2; exit 1; }
trap 'fail "Onverwachte fout op regel $LINENO."' ERR

sudo -n true 2>/dev/null || fail "sudo vraagt een wachtwoord. Voer eerst client/setup_ssh.sh uit."

# --- 1. Folders ----------------------------------------------------------------
log "Folders aanmaken in $BASE_DIR ..."
mkdir -p "$BASE_DIR" "$BASE_DIR/logs"

# --- 2. Pakketten en Docker -----------------------------------------------------
ontbrekend=()
command -v git  >/dev/null 2>&1 || ontbrekend+=(git)
command -v curl >/dev/null 2>&1 || ontbrekend+=(curl)
if ! command -v docker >/dev/null 2>&1; then
    log "Docker is niet geïnstalleerd en wordt geïnstalleerd (pakket docker.io)."
    ontbrekend+=(docker.io)
else
    log "Docker is al geïnstalleerd: $(docker --version)"
fi
# buildx = BuildKit-builder (de legacy builder is deprecated)
if ! docker buildx version >/dev/null 2>&1; then
    ontbrekend+=(docker-buildx)
fi

# De root-schijf van ubuntu-te is klein (±3 GB); het datavolume /data is groter.
# Images en containers daarom op /data/docker bewaren (voor Docker start).
# Docker 29 gebruikt standaard de containerd image store, die images in
# /var/lib/containerd (root-schijf) zet, ongeacht data-root. Met
# containerd-snapshotter=false komt alles (overlay2) echt in /data/docker.
if mountpoint -q /data && ! grep -qs containerd-snapshotter /etc/docker/daemon.json; then
    log "Docker-opslag instellen op /data/docker (data-root, overlay2)..."
    sudo -n mkdir -p /etc/docker /data/docker
    echo '{ "data-root": "/data/docker", "features": { "containerd-snapshotter": false } }' \
        | sudo -n tee /etc/docker/daemon.json >/dev/null
    if systemctl is-active --quiet docker; then sudo -n systemctl restart docker; fi
fi

if ((${#ontbrekend[@]})); then
    log "Installeren: ${ontbrekend[*]}"
    sudo -n apt-get update -qq
    sudo -n env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${ontbrekend[@]}"
    sudo -n apt-get clean   # gedownloade .deb-bestanden verwijderen (root-schijf is klein)
fi

# --- 3. Docker-service activeren en starten ----------------------------------------
log "Docker-service activeren en starten..."
sudo -n systemctl enable --now docker >/dev/null 2>&1 || sudo -n systemctl start docker
systemctl is-active --quiet docker || fail "De Docker-service is niet actief."
log "Docker-service: $(systemctl is-active docker) / $(systemctl is-enabled docker)"

# Gebruiker toevoegen aan de groep docker (docker zonder sudo na opnieuw inloggen)
if ! id -nG "$USER" | tr ' ' '\n' | grep -qx docker; then
    sudo -n usermod -aG docker "$USER" && log "Gebruiker $USER toegevoegd aan de groep docker."
fi

# --- 4. Werking controleren --------------------------------------------------------
log "Controle: docker info"
sudo -n docker info --format '[PREP-DOCKER]   Server {{.ServerVersion}} | storage {{.Driver}} | data-root {{.DockerRootDir}} | containers {{.Containers}}'

log "Controle: hello-world container"
HELLO="$(sudo -n docker run --rm hello-world 2>&1 || true)"
if [[ "$HELLO" == *"Hello from Docker"* ]]; then
    log "  hello-world: OK (Docker kan images downloaden en containers starten)"
else
    fail "hello-world mislukt. Controleer de internettoegang (NAT op router-1) en DNS."
fi

log "Klaar. Docker is operationeel."
