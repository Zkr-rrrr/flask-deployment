"""Unit tests voor flask_app_login (signup, login, dashboard, wachtwoord, logout).

Uitvoeren (vanuit de map van de repository, met de venv actief):
    python -m unittest discover -s tests -v

Elke test krijgt een NIEUWE, lege SQLite-database in een tijdelijke map.
De echte login.db van de server wordt dus nooit aangeraakt.
"""
import os
import sqlite3
import tempfile
import unittest
from pathlib import Path

# Vóór het laden van de app: database naar een tijdelijke map laten wijzen
_TMP = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
os.environ["LOGIN_DB"] = str(Path(_TMP.name) / "import.db")

from helpers import laad_app  # noqa: E402

la = laad_app("flask_app_login")

WACHTWOORD = "Geheim-123"


class LoginTestBasis(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(ignore_cleanup_errors=True)
        la.DATABASE = Path(self.tmp.name) / "test_login.db"
        la.init_db()
        la.app.config["TESTING"] = True
        self.client = la.app.test_client()

    def tearDown(self):
        self.tmp.cleanup()

    # --- hulpfuncties -------------------------------------------------------
    def signup(self, gebruiker="alice", ww=WACHTWOORD, bevestig=None):
        return self.client.post(
            "/signup",
            data={"username": gebruiker, "password": ww,
                  "confirm_password": ww if bevestig is None else bevestig},
            follow_redirects=True,
        )

    def login(self, gebruiker="alice", ww=WACHTWOORD):
        return self.client.post(
            "/login", data={"username": gebruiker, "password": ww}, follow_redirects=True
        )

    def rij(self, gebruiker="alice"):
        with sqlite3.connect(la.DATABASE) as db:
            db.row_factory = sqlite3.Row
            return db.execute("SELECT * FROM users WHERE username = ?", (gebruiker,)).fetchone()


class TestHealthEnDatabase(LoginTestBasis):
    def test_health(self):
        data = self.client.get("/health").get_json()
        self.assertEqual(data["app"], "flask_app_login")
        self.assertEqual(data["status"], "ok")
        self.assertEqual(data["version"], la.APP_VERSION)

    def test_tabel_users_bestaat(self):
        with sqlite3.connect(la.DATABASE) as db:
            kolommen = [r[1] for r in db.execute("PRAGMA table_info(users)")]
        for kolom in ("id", "username", "password_hash", "account_created", "last_login", "num_logins"):
            self.assertIn(kolom, kolommen)


class TestSignup(LoginTestBasis):
    def test_account_aanmaken(self):
        html = self.signup().get_data(as_text=True)
        self.assertIn("Account aangemaakt", html)
        self.assertIsNotNone(self.rij())

    def test_wachtwoord_wordt_gehasht(self):
        self.signup()
        opgeslagen = self.rij()["password_hash"]
        self.assertNotEqual(opgeslagen, WACHTWOORD)          # nooit in klare tekst
        self.assertNotIn(WACHTWOORD, opgeslagen)

    def test_dubbele_gebruiker_geweigerd(self):
        self.signup()
        html = self.signup().get_data(as_text=True)
        self.assertIn("bestaat al", html)

    def test_te_kort_wachtwoord(self):
        html = self.signup(ww="kort").get_data(as_text=True)
        self.assertIn("minstens 8 tekens", html)
        self.assertIsNone(self.rij())

    def test_wachtwoorden_verschillen(self):
        html = self.signup(bevestig="Iets-anders-1").get_data(as_text=True)
        self.assertIn("komen niet overeen", html)
        self.assertIsNone(self.rij())


class TestLogin(LoginTestBasis):
    def test_geldige_login_toont_dashboard(self):
        self.signup()
        html = self.login().get_data(as_text=True)
        self.assertIn("Welkom, alice!", html)
        self.assertEqual(self.rij()["num_logins"], 1)

    def test_fout_wachtwoord_geweigerd(self):
        self.signup()
        html = self.login(ww="Fout-wachtwoord").get_data(as_text=True)
        self.assertIn("Ongeldige gebruikersnaam of wachtwoord", html)
        self.assertNotIn("Welkom", html)
        self.assertEqual(self.rij()["num_logins"], 0)

    def test_onbekende_gebruiker_geweigerd(self):
        html = self.login(gebruiker="bestaat_niet").get_data(as_text=True)
        self.assertIn("Ongeldige gebruikersnaam of wachtwoord", html)

    def test_dashboard_vraagt_login(self):
        antwoord = self.client.get("/dashboard")
        self.assertEqual(antwoord.status_code, 302)
        self.assertIn("/login", antwoord.headers["Location"])

    def test_logout(self):
        self.signup()
        self.login()
        html = self.client.get("/logout", follow_redirects=True).get_data(as_text=True)
        self.assertIn("uitgelogd", html)
        self.assertEqual(self.client.get("/dashboard").status_code, 302)


class TestWachtwoordWijzigen(LoginTestBasis):
    def test_wachtwoord_wijzigen(self):
        self.signup()
        self.login()
        nieuw = "Nieuw-wachtwoord-9"
        html = self.client.post(
            "/change-password",
            data={"old_password": WACHTWOORD, "new_password": nieuw, "confirm_password": nieuw},
            follow_redirects=True,
        ).get_data(as_text=True)
        self.assertIn("gewijzigd", html)
        self.client.get("/logout")
        self.assertIn("Ongeldige", self.login(ww=WACHTWOORD).get_data(as_text=True))
        self.assertIn("Welkom, alice!", self.login(ww=nieuw).get_data(as_text=True))


if __name__ == "__main__":
    unittest.main()
