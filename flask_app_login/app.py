import os
import socket
import sqlite3
from datetime import datetime, timezone
from functools import wraps
from pathlib import Path

from flask import Flask, flash, jsonify, redirect, render_template, request, session, url_for
from werkzeug.security import check_password_hash, generate_password_hash

app = Flask(__name__)
app.secret_key = os.environ.get("FLASK_SECRET_KEY", "lab-only-change-this-secret-key")

# Standaard naast app.py; in Docker wijst LOGIN_DB naar een volume zodat accounts
# een nieuwe deployment overleven.
DATABASE = Path(os.environ.get("LOGIN_DB", Path(__file__).with_name("login.db")))

APP_VERSION = "1.0"
DEPLOY_MODE = os.environ.get("DEPLOY_MODE", "lokaal")


@app.context_processor
def deployment_info():
    return {"version": APP_VERSION, "deploy_mode": DEPLOY_MODE, "hostname": socket.gethostname()}


def get_db():
    DATABASE.parent.mkdir(parents=True, exist_ok=True)
    db = sqlite3.connect(DATABASE)
    db.row_factory = sqlite3.Row
    return db


def init_db():
    with get_db() as db:
        db.execute(
            """CREATE TABLE IF NOT EXISTS users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                username TEXT NOT NULL UNIQUE,
                password_hash TEXT NOT NULL,
                account_created TEXT NOT NULL,
                last_login TEXT,
                num_logins INTEGER NOT NULL DEFAULT 0
            )"""
        )


def login_required(route_function):
    @wraps(route_function)
    def decorated(*args, **kwargs):
        if "user_id" not in session:
            flash("Log eerst in om deze pagina te bekijken.", "warning")
            return redirect(url_for("login"))
        return route_function(*args, **kwargs)

    return decorated


@app.route("/")
def index():
    if "user_id" in session:
        return redirect(url_for("dashboard"))
    return redirect(url_for("login"))


@app.route("/health")
def health():
    """Eenvoudige controle voor de testscripts (curl .../health)."""
    return jsonify(app="flask_app_login", status="ok", version=APP_VERSION, mode=DEPLOY_MODE)


@app.route("/signup", methods=["GET", "POST"])
def signup():
    if request.method == "POST":
        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")
        confirm = request.form.get("confirm_password", "")

        if not username or not password:
            flash("Vul een gebruikersnaam en wachtwoord in.", "error")
        elif len(password) < 8:
            flash("Het wachtwoord moet minstens 8 tekens bevatten.", "error")
        elif password != confirm:
            flash("De wachtwoorden komen niet overeen.", "error")
        else:
            created = datetime.now(timezone.utc).isoformat(timespec="seconds")
            try:
                with get_db() as db:
                    db.execute(
                        "INSERT INTO users (username, password_hash, account_created, num_logins) "
                        "VALUES (?, ?, ?, 0)",
                        (username, generate_password_hash(password), created),
                    )
                flash("Account aangemaakt. Je kunt nu inloggen.", "success")
                return redirect(url_for("login"))
            except sqlite3.IntegrityError:
                flash("Deze gebruikersnaam bestaat al.", "error")

    return render_template("signup.html")


@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")
        with get_db() as db:
            user = db.execute("SELECT * FROM users WHERE username = ?", (username,)).fetchone()

        if user is None or not check_password_hash(user["password_hash"], password):
            flash("Ongeldige gebruikersnaam of wachtwoord.", "error")
        else:
            login_time = datetime.now(timezone.utc).isoformat(timespec="seconds")
            with get_db() as db:
                db.execute(
                    "UPDATE users SET last_login = ?, num_logins = num_logins + 1 WHERE id = ?",
                    (login_time, user["id"]),
                )
            session.clear()
            session["user_id"] = user["id"]
            session["username"] = user["username"]
            return redirect(url_for("dashboard"))

    return render_template("login.html")


@app.route("/dashboard")
@login_required
def dashboard():
    with get_db() as db:
        user = db.execute(
            "SELECT username, account_created, last_login, num_logins FROM users WHERE id = ?",
            (session["user_id"],),
        ).fetchone()
    if user is None:
        session.clear()
        return redirect(url_for("login"))
    return render_template("dashboard.html", user=user)


@app.route("/change-password", methods=["GET", "POST"])
@login_required
def change_password():
    if request.method == "POST":
        old_password = request.form.get("old_password", "")
        new_password = request.form.get("new_password", "")
        confirm = request.form.get("confirm_password", "")

        with get_db() as db:
            user = db.execute("SELECT * FROM users WHERE id = ?", (session["user_id"],)).fetchone()
            if user is None or not check_password_hash(user["password_hash"], old_password):
                flash("Het huidige wachtwoord is niet correct.", "error")
            elif len(new_password) < 8:
                flash("Het nieuwe wachtwoord moet minstens 8 tekens bevatten.", "error")
            elif new_password != confirm:
                flash("De nieuwe wachtwoorden komen niet overeen.", "error")
            else:
                db.execute(
                    "UPDATE users SET password_hash = ? WHERE id = ?",
                    (generate_password_hash(new_password), session["user_id"]),
                )
                flash("Je wachtwoord is gewijzigd.", "success")
                return redirect(url_for("dashboard"))

    return render_template("change_password.html")


@app.route("/logout")
@login_required
def logout():
    session.clear()
    flash("Je bent uitgelogd.", "success")
    return redirect(url_for("login"))


init_db()

if __name__ == "__main__":
    # 0.0.0.0 maakt de applicatie bereikbaar vanaf andere machines in het lab.
    app.run(host="0.0.0.0", port=5555, debug=False)
