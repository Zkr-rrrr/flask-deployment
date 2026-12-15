#!/usr/bin/env bash
# Gemeenschappelijke functies voor client/setup_ssh.sh, deploy.sh en test_extern.sh
# (Git Bash op Windows, of eender welke Linux/macOS-shell).

CLIENT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(dirname "$CLIENT_DIR")"
# shellcheck source=deploy.conf
source "$CLIENT_DIR/deploy.conf"

# Router-IP mag als argument meegegeven worden (heeft voorrang op deploy.conf)
[[ -n "${ARG_ROUTER_IP:-}" ]] && ROUTER_IP="$ARG_ROUTER_IP"
if [[ -z "${ROUTER_IP:-}" ]]; then
    echo "[FOUT] Geen ROUTER_IP. Vul het in in client/deploy.conf of geef het mee als argument." >&2
    echo "       (router-1 console: show ip interface brief -> IP van Ethernet0/0)" >&2
    exit 1
fi

TARGET="$SSH_USER@$ROUTER_IP"
KNOWN_HOSTS="$HOME/.ssh/known_hosts_cml"
SSH_OPTS=(-p "$SSH_PORT"
          -o "UserKnownHostsFile=$KNOWN_HOSTS"
          -o StrictHostKeyChecking=accept-new
          -o ConnectTimeout=10
          -o ServerAliveInterval=15)

RESULT_DIR="$REPO_ROOT/docs/testresultaten"
mkdir -p "$RESULT_DIR"
TIMESTAMP="$(date +%Y%m%d_%H%M%S)"

stap() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
info() { printf '    %s\n' "$*"; }
fout() { printf '\033[1;31m[FOUT]\033[0m %s\n' "$*" >&2; exit 1; }

# Commando op de server uitvoeren zonder wachtwoord (sleutel + sudo NOPASSWD)
remote() { ssh "${SSH_OPTS[@]}" -o BatchMode=yes "$TARGET" "$@"; }
