#!/usr/bin/env bash
# =============================================================================
# DEEL 1 - Beide Flask-applicaties starten in de Python venv
#   - stopt een vorige versie (PID-bestand) en eventuele Docker-containers
#     die dezelfde poort bezetten
#   - start flask_app (5050) en flask_app_login (5555) op de achtergrond (nohup)
#   - controleert via /health of beide applicaties effectief antwoorden
# Voer eerst prep_venv.sh uit (client/deploy.sh doet dat automatisch).
# =============================================================================
set -Eeuo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="${REPO_DIR:-$(dirname "$SCRIPT_DIR")}"
BASE_DIR="${BASE_DIR:-$HOME/flask_deploy}"
VENV_DIR="${VENV_DIR:-$BASE_DIR/venv}"
LOG_DIR="$BASE_DIR/logs"
RUN_DIR="$BASE_DIR/run"
DATA_DIR="$BASE_DIR/data"
PYTHON="$VENV_DIR/bin/python"

# naam:poort
APPS=("flask_app:5050" "flask_app_login:5555")

log()  { printf '[DEPLOY-VENV] %s\n' "$*"; }
fail() { printf '[DEPLOY-VENV][FOUT] %s\n' "$*" >&2; exit 1; }

[[ -x "$PYTHON" ]] || fail "Geen venv gevonden in $VENV_DIR. Voer eerst scripts/prep_venv.sh uit."
mkdir -p "$LOG_DIR" "$RUN_DIR" "$DATA_DIR"

# Eén geheime sleutel per server voor de Flask-sessies (wordt één keer aangemaakt).
SECRET_FILE="$BASE_DIR/secret_key"
if [[ ! -s "$SECRET_FILE" ]]; then
    od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > "$SECRET_FILE"
    chmod 600 "$SECRET_FILE"
fi

poort_bezet() { [[ -n "$(ss -ltnH "sport = :$1" 2>/dev/null)" ]]; }

stop_vorige() {
    local naam="$1" poort="$2" pidfile="$RUN_DIR/$1.pid"

    # Vorige venv-versie stoppen
    if [[ -f "$pidfile" ]]; then
        local pid; pid="$(cat "$pidfile" 2>/dev/null || true)"
        if [[ "$pid" =~ ^[0-9]+$ ]] && kill -0 "$pid" 2>/dev/null; then
            log "$naam: vorige versie stoppen (PID $pid)..."
            kill "$pid" 2>/dev/null || true
            for _ in {1..10}; do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
            kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
        fi
        rm -f "$pidfile"
    fi

    # Een Docker-container uit deel 2 met dezelfde naam zou de poort bezetten
    local container="${naam//_/-}"
    if command -v docker >/dev/null 2>&1 && [[ -n "$(sudo -n docker ps -q --filter "name=^${container}$" 2>/dev/null)" ]]; then
        log "$naam: Docker-container '$container' stoppen om poort $poort vrij te maken..."
        sudo -n docker rm -f "$container" >/dev/null
    fi

    sleep 1
    if poort_bezet "$poort"; then
        ss -ltnp "sport = :$poort" >&2 || true
        fail "Poort $poort is nog bezet door een ander proces."
    fi
}

start_app() {
    local naam="$1" poort="$2"
    local app_dir="$REPO_DIR/$naam" logfile="$LOG_DIR/$naam.log" pidfile="$RUN_DIR/$naam.pid"
    [[ -f "$app_dir/app.py" ]] || fail "Bestand ontbreekt: $app_dir/app.py"

    stop_vorige "$naam" "$poort"

    log "$naam starten op poort $poort..."
    (
        cd "$app_dir"
        DEPLOY_MODE=venv \
        LOGIN_DB="$DATA_DIR/login.db" \
        FLASK_SECRET_KEY="$(cat "$SECRET_FILE")" \
        nohup "$PYTHON" app.py >"$logfile" 2>&1 &
        echo $! >"$pidfile"
    )

    # Wachten tot de applicatie antwoordt (max. 20 s)
    local pid; pid="$(cat "$pidfile")"
    for _ in {1..20}; do
        if ! kill -0 "$pid" 2>/dev/null; then
            tail -n 30 "$logfile" >&2 || true
            fail "$naam is gestopt tijdens het opstarten (zie hierboven)."
        fi
        if curl -fsS --max-time 2 "http://127.0.0.1:$poort/health" >/dev/null 2>&1; then
            log "$naam draait (PID $pid) -> $(curl -fsS --max-time 2 "http://127.0.0.1:$poort/health")"
            return 0
        fi
        sleep 1
    done
    tail -n 30 "$logfile" >&2 || true
    fail "$naam antwoordt niet op poort $poort."
}

log "Broncode: $REPO_DIR ($(git -C "$REPO_DIR" log -1 --format='%h %s' 2>/dev/null || echo 'geen git'))"
for entry in "${APPS[@]}"; do
    start_app "${entry%%:*}" "${entry##*:}"
done

log "Deployment voltooid. Luisterende poorten:"
ss -ltn | awk 'NR==1 || /:(5050|5555) /'

# SQLite-database van flask_app_login controleren.
# Wachtwoorden en password_hash worden bewust niet weergegeven.
DB_FILE="$DATA_DIR/login.db"
for _ in {1..10}; do [[ -f "$DB_FILE" ]] && break; sleep 1; done
[[ -f "$DB_FILE" ]] || fail "login.db werd niet aangemaakt in $DATA_DIR."
"$PYTHON" - "$DB_FILE" <<'PY' || fail "Databasecontrole mislukt."
import sqlite3, sys
con = sqlite3.connect(sys.argv[1])
tabellen = [r[0] for r in con.execute("SELECT name FROM sqlite_master WHERE type='table'")]
if "users" not in tabellen:
    sys.exit("[DATABASE] De tabel 'users' bestaat niet.")
users = con.execute("SELECT username, account_created, last_login, num_logins FROM users").fetchall()
print(f"[DATABASE] {sys.argv[1]}: tabel users OK, {len(users)} gebruiker(s)")
for u in users:
    print(f"[DATABASE]   {u[0]} | aangemaakt {u[1]} | laatste login {u[2]} | logins {u[3]}")
con.close()
PY

log "Intern: http://10.123.0.254:5050  en  http://10.123.0.254:5555"
log "Extern:  http://<extern IP router-1>:50505  en  :55555"
log "Logs:    $LOG_DIR | stoppen: scripts/stop_venv_apps.sh"
