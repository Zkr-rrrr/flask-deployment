
#!/usr/bin/env bash
set -Eeuo pipefail

# Implementatiescript voor beide Flask-toepassingen op LABVM.
# Het script haalt eerst de nieuwste GitHub-versie op, voert prep_venv.sh uit
# en start daarna beide toepassingen op de achtergrond.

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

# Haal de nieuwste versie op wanneer dit script vanuit een Git-repository draait.
if git -C "$SCRIPT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    log "Nieuwste versie ophalen uit GitHub..."
    git -C "$SCRIPT_DIR" pull --ff-only
else
    log "Geen Git-repository gevonden; lokale bestanden worden gebruikt."
    log "Tip: kloon eerst de GitHub-repository op LABVM."
fi

log "De Python-omgeving voorbereiden..."
"$SCRIPT_DIR/prep_venv.sh"

[[ -x "$PYTHON" ]] || fail "Python uit de virtuele omgeving werd niet gevonden."

start_app() {
    local app_dir="$1"
    local app_name="$2"
    local port="$3"
    local app_file="$SCRIPT_DIR/$app_dir/app.py"
    local pid_file="$SCRIPT_DIR/$app_dir/app.pid"
    local log_file="$SCRIPT_DIR/$app_dir/app.log"

    [[ -f "$app_file" ]] || fail "Bestand ontbreekt: $app_file"

    # Stop een vorige versie die door dit script werd gestart.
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
                log "Proces $old_pid reageert niet; geforceerd stoppen..."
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

    sleep 2
    local new_pid
    new_pid="$(cat "$pid_file")"
    if ! kill -0 "$new_pid" 2>/dev/null; then
        echo "[FOUT] $app_name kon niet starten. Laatste logregels:" >&2
        tail -n 40 "$log_file" >&2 || true
        fail "$app_name is niet actief."
    fi

    log "$app_name draait (PID $new_pid). Logbestand: $log_file"
}

# De juiste paden volgens de GitHub-repositorystructuur.
start_app "flask_app/flask_app" "Flask App" "5050"
start_app "flask_app_login/flask_app_login" "Flask App Login" "5555"

log "Deployment voltooid."
echo "Flask App:       http://127.0.0.1:5050"
echo "Flask App Login: http://127.0.0.1:5555"
echo "Controleer de processen met: ps -ef | grep '[p]ython app.py'"
echo "Bekijk de logs in flask_app/flask_app/app.log en flask_app_login/flask_app_login/app.log"
