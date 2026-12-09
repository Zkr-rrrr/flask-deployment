
#!/usr/bin/env bash
set -Eeuo pipefail

# Implementatiescript voor beide Flask-toepassingen op LABVM.
# Haalt de nieuwste versie op uit GitHub, bereidt de VENV voor,
# start beide toepassingen en controleert de SQLite-database.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="$SCRIPT_DIR/python_env"
PYTHON="$VENV_DIR/bin/python"

log() {
    echo "[DEPLOYMENT] $*"
}

fail() {
    echo "[FOUT] $*" >&2
    exit 1
}

# 1. Nieuwste versie ophalen uit GitHub
if git -C "$SCRIPT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    log "Nieuwste versie ophalen uit GitHub..."
    git -C "$SCRIPT_DIR" pull --ff-only
else
    log "Geen Git-repository gevonden; lokale bestanden worden gebruikt."
fi

# 2. Python VENV voorbereiden
log "De Python-omgeving voorbereiden..."
"$SCRIPT_DIR/prep_venv.sh"

[[ -x "$PYTHON" ]] || fail "Python uit de virtuele omgeving werd niet gevonden."

# 3. Flask-applicatie starten
start_app() {
    local app_dir="$1"
    local app_name="$2"
    local port="$3"

    local app_file="$SCRIPT_DIR/$app_dir/app.py"
    local pid_file="$SCRIPT_DIR/$app_dir/app.pid"
    local log_file="$SCRIPT_DIR/$app_dir/app.log"

    [[ -f "$app_file" ]] || fail "Bestand ontbreekt: $app_file"

    mkdir -p "$SCRIPT_DIR/$app_dir"

    # Vorige versie stoppen indien deze actief is.
    if [[ -f "$pid_file" ]]; then
        local old_pid
        old_pid="$(cat "$pid_file" 2>/dev/null || true)"

        if [[ "$old_pid" =~ ^[0-9]+$ ]] && kill -0 "$old_pid" 2>/dev/null; then
            log "Vorige versie van $app_name stoppen (PID $old_pid)..."
            kill "$old_pid" 2>/dev/null || true

            for _ in {1..10}; do
                kill -0 "$old_pid" 2>/dev/null || break
                sleep 1
            done

            if kill -0 "$old_pid" 2>/dev/null; then
                kill -9 "$old_pid" 2>/dev/null || true
            fi
        fi

        rm -f "$pid_file"
    fi

    log "$app_name starten op poort $port..."

    (
        cd "$SCRIPT_DIR/$app_dir"
        nohup "$PYTHON" app.py > "$log_file" 2>&1 &
        echo $! > "$pid_file"
    )

    sleep 3

    local new_pid
    new_pid="$(cat "$pid_file")"

    if ! kill -0 "$new_pid" 2>/dev/null; then
        tail -n 40 "$log_file" >&2 || true
        fail "$app_name kon niet starten."
    fi

    log "$app_name draait (PID $new_pid)."
    log "Logbestand: $log_file"
}

# 4. Beide Flask-applicaties starten
start_app "flask_app/flask_app" "Flask App" "5050"
start_app "flask_app_login/flask_app_login" "Flask App Login" "5555"

# 5. SQLite-database controleren
log "SQLite-database controleren..."

DB_FILE="$SCRIPT_DIR/flask_app_login/flask_app_login/login.db"

# Wacht tot de applicatie de database heeft aangemaakt.
for _ in {1..10}; do
    [[ -f "$DB_FILE" ]] && break
    sleep 1
done

[[ -f "$DB_FILE" ]] || fail "login.db werd niet aangemaakt."

# Controleer de tabel en toon gebruikersinformatie.
# Wachtwoorden en password_hash worden bewust niet weergegeven.
"$PYTHON" - "$DB_FILE" <<'PY'
import sqlite3
import sys

db_file = sys.argv[1]

try:
    connection = sqlite3.connect(db_file)
    cursor = connection.cursor()

    tables = cursor.execute(
        "SELECT name FROM sqlite_master WHERE type='table'"
    ).fetchall()

    if ("users",) not in tables:
        raise RuntimeError("De tabel 'users' bestaat niet.")

    users = cursor.execute("""
        SELECT username, account_created, last_login, num_logins
        FROM users
    """).fetchall()

    print("\n[DATABASE] SQLite-database succesvol gecontroleerd.")
    print("[DATABASE] Tabel: users")
    print("[DATABASE] Aantal gebruikers:", len(users))

    for user in users:
        print(
            f"Gebruiker: {user[0]} | "
            f"Aangemaakt: {user[1]} | "
            f"Laatste login: {user[2]} | "
            f"Aantal logins: {user[3]}"
        )

    connection.close()

except Exception as error:
    print("[FOUT] Databasecontrole mislukt:", error, file=sys.stderr)
    sys.exit(1)
PY

log "Deployment voltooid!"

echo ""
echo "======================================"
echo "         DEPLOYMENT RESULTAAT"
echo "======================================"
echo "Flask App:       http://127.0.0.1:5050"
echo "Flask App Login: http://127.0.0.1:5555"
echo ""
echo "Database: $DB_FILE"
echo ""
echo "Actieve processen:"
echo "ps -ef | grep '[p]ython app.py'"
echo ""
echo "Logbestanden:"
echo "flask_app/flask_app/app.log"
echo "flask_app_login/flask_app_login/app.log"
echo "======================================"
