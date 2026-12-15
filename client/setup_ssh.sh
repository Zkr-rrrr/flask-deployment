#!/usr/bin/env bash
# =============================================================================
# EENMALIGE VOORBEREIDING (Windows-pc in Git Bash  ->  ubuntu-te in CML Free)
#   1. SSH-sleutel aanmaken (als die nog niet bestaat)
#   2. publieke sleutel op ubuntu-te plaatsen (vraagt 1x het wachtwoord: cisco)
#   3. sudo zonder wachtwoord voor de gebruiker cisco (vraagt 1x het wachtwoord)
# Daarna verlopen alle deployments volledig automatisch, zonder manuele stappen.
# Opnieuw uitvoeren is nodig wanneer de ubuntu-te node opnieuw aangemaakt wordt.
#
# Gebruik:  ./client/setup_ssh.sh [ROUTER_IP]
# =============================================================================
set -Eeuo pipefail
ARG_ROUTER_IP="${1:-}"
source "$(dirname "$0")/common.sh"

stap "1. SSH-sleutel"
KEY="$HOME/.ssh/id_ed25519"
if [[ -f "$KEY" ]]; then
    info "Bestaande sleutel wordt gebruikt: $KEY"
else
    mkdir -p "$HOME/.ssh"
    ssh-keygen -t ed25519 -N "" -C "flask-deploy" -f "$KEY"
fi
PUBKEY="$(cat "$KEY.pub")"

stap "2. Oude host key van [$ROUTER_IP]:$SSH_PORT vergeten (lab kan opnieuw aangemaakt zijn)"
touch "$KNOWN_HOSTS"
ssh-keygen -f "$KNOWN_HOSTS" -R "[$ROUTER_IP]:$SSH_PORT" >/dev/null 2>&1 || true

stap "3. Publieke sleutel op ubuntu-te plaatsen (wachtwoord: cisco)"
ssh "${SSH_OPTS[@]}" "$TARGET" \
    "mkdir -p ~/.ssh && chmod 700 ~/.ssh && touch ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys && \
     (grep -qxF '$PUBKEY' ~/.ssh/authorized_keys || echo '$PUBKEY' >> ~/.ssh/authorized_keys) && echo '    sleutel geplaatst op' \$(hostname)"

stap "4. sudo zonder wachtwoord voor $SSH_USER (enkel voor dit lab)"
if remote "sudo -n true" 2>/dev/null; then
    info "sudo werkt al zonder wachtwoord."
else
    info "Geef het sudo-wachtwoord van $SSH_USER (cisco) wanneer erom gevraagd wordt."
    ssh -t "${SSH_OPTS[@]}" "$TARGET" \
        "echo \"\$USER ALL=(ALL) NOPASSWD:ALL\" | sudo tee /etc/sudoers.d/90-flask-deploy >/dev/null && sudo chmod 440 /etc/sudoers.d/90-flask-deploy"
fi

stap "5. Controle"
remote 'echo "    SSH zonder wachtwoord: OK ($(whoami)@$(hostname), $(hostname -I | cut -d" " -f1))"; sudo -n true && echo "    sudo zonder wachtwoord: OK"'
info "Klaar. Volgende stap:  ./client/deploy.sh venv   of   ./client/deploy.sh docker"
