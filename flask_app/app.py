import os
import socket
from datetime import datetime

import requests
from flask import Flask, jsonify, render_template

app = Flask(__name__)

# Versienummer: verhoog dit bij elke wijziging om een nieuwe deployment aan te tonen.
APP_VERSION = "1.1"
# venv of docker: wordt door het deploymentscript ingesteld.
DEPLOY_MODE = os.environ.get("DEPLOY_MODE", "lokaal")

WEATHER_URL = "https://api.open-meteo.com/v1/forecast"
BRUSSELS = {"latitude": 50.8503, "longitude": 4.3517}


def beschrijf_weer(code: int) -> str:
    """Zet een Open-Meteo-weercode om naar een leesbare beschrijving."""
    beschrijvingen = {
        0: "Helder",
        1: "Overwegend helder",
        2: "Gedeeltelijk bewolkt",
        3: "Bewolkt",
        45: "Mist",
        48: "Rijpmist",
        51: "Lichte motregen",
        53: "Motregen",
        55: "Dichte motregen",
        61: "Lichte regen",
        63: "Regen",
        65: "Zware regen",
        71: "Lichte sneeuw",
        73: "Sneeuw",
        75: "Zware sneeuw",
        80: "Lichte regenbuien",
        81: "Regenbuien",
        82: "Zware regenbuien",
        95: "Onweer",
        96: "Onweer met lichte hagel",
        99: "Onweer met zware hagel",
    }
    return beschrijvingen.get(code, f"Onbekende weercode ({code})")


def haal_weer_op() -> dict:
    parameters = {
        **BRUSSELS,
        "current": (
            "temperature_2m,relative_humidity_2m,apparent_temperature,"
            "weather_code,wind_speed_10m"
        ),
        "timezone": "Europe/Brussels",
    }

    try:
        antwoord = requests.get(WEATHER_URL, params=parameters, timeout=10)
        antwoord.raise_for_status()
        actueel = antwoord.json().get("current", {})
        code = int(actueel.get("weather_code", -1))
        return {
            "temperature": actueel.get("temperature_2m"),
            "humidity": actueel.get("relative_humidity_2m"),
            "feels_like": actueel.get("apparent_temperature"),
            "condition": beschrijf_weer(code),
            "wind_speed": actueel.get("wind_speed_10m"),
            "time": actueel.get("time"),
            "error": None,
        }
    except (requests.RequestException, ValueError, TypeError) as fout:
        return {
            "temperature": None,
            "humidity": None,
            "feels_like": None,
            "condition": None,
            "wind_speed": None,
            "time": None,
            "error": f"De weergegevens konden niet worden opgehaald: {fout}",
        }


@app.route("/")
def index():
    return render_template(
        "index.html",
        current_time=datetime.now().astimezone().strftime("%d-%m-%Y %H:%M:%S %Z"),
        weather=haal_weer_op(),
        version=APP_VERSION,
        deploy_mode=DEPLOY_MODE,
        hostname=socket.gethostname(),
    )


@app.route("/health")
def health():
    """Eenvoudige controle voor de testscripts (curl .../health)."""
    return jsonify(app="flask_app", status="ok", version=APP_VERSION, mode=DEPLOY_MODE)


if __name__ == "__main__":
    # 0.0.0.0 maakt de applicatie bereikbaar vanaf andere machines in het lab.
    app.run(host="0.0.0.0", port=5050, debug=False)
