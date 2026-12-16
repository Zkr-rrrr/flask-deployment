"""Unit tests voor flask_app (weer, datum en kaart van Brussel).

Uitvoeren (vanuit de map van de repository, met de venv actief):
    python -m unittest discover -s tests -v

De weer-API wordt NIET echt opgeroepen: requests.get wordt vervangen door een
nep-antwoord (unittest.mock). Zo test je alleen je eigen code, ook zonder internet.
"""
import unittest
from unittest import mock

import requests

from helpers import laad_app

fa = laad_app("flask_app")


def nep_antwoord(data):
    """Maak een nep-antwoord dat zich gedraagt als requests.Response."""
    antwoord = mock.Mock()
    antwoord.json.return_value = data
    antwoord.raise_for_status.return_value = None
    return antwoord


WEER_OK = {
    "current": {
        "temperature_2m": 12.3,
        "relative_humidity_2m": 81,
        "apparent_temperature": 10.1,
        "weather_code": 3,
        "wind_speed_10m": 14.4,
        "time": "2026-12-16T12:00",
    }
}


class TestBeschrijfWeer(unittest.TestCase):
    """De functie beschrijf_weer() zet een weercode om naar tekst."""

    def test_bekende_codes(self):
        self.assertEqual(fa.beschrijf_weer(0), "Helder")
        self.assertEqual(fa.beschrijf_weer(3), "Bewolkt")
        self.assertEqual(fa.beschrijf_weer(63), "Regen")
        self.assertEqual(fa.beschrijf_weer(95), "Onweer")

    def test_onbekende_code(self):
        self.assertEqual(fa.beschrijf_weer(42), "Onbekende weercode (42)")


class TestHaalWeerOp(unittest.TestCase):
    """De functie haal_weer_op() met een nep-API."""

    @mock.patch.object(fa.requests, "get")
    def test_geslaagd_antwoord(self, nep_get):
        nep_get.return_value = nep_antwoord(WEER_OK)
        weer = fa.haal_weer_op()
        self.assertIsNone(weer["error"])
        self.assertEqual(weer["temperature"], 12.3)
        self.assertEqual(weer["humidity"], 81)
        self.assertEqual(weer["condition"], "Bewolkt")
        # de juiste coördinaten van Brussel worden meegestuurd
        parameters = nep_get.call_args.kwargs["params"]
        self.assertEqual(parameters["latitude"], 50.8503)
        self.assertEqual(parameters["longitude"], 4.3517)

    @mock.patch.object(fa.requests, "get", side_effect=requests.ConnectionError("geen netwerk"))
    def test_geen_internet(self, _nep_get):
        weer = fa.haal_weer_op()
        self.assertIsNone(weer["temperature"])
        self.assertIn("konden niet worden opgehaald", weer["error"])


class TestRoutes(unittest.TestCase):
    """De webpagina's, getest met de Flask test client (zonder echte server)."""

    def setUp(self):
        self.client = fa.app.test_client()

    def test_health(self):
        antwoord = self.client.get("/health")
        self.assertEqual(antwoord.status_code, 200)
        data = antwoord.get_json()
        self.assertEqual(data["app"], "flask_app")
        self.assertEqual(data["status"], "ok")
        self.assertEqual(data["version"], fa.APP_VERSION)

    @mock.patch.object(fa.requests, "get")
    def test_hoofdpagina_toont_weer_en_versie(self, nep_get):
        nep_get.return_value = nep_antwoord(WEER_OK)
        antwoord = self.client.get("/")
        self.assertEqual(antwoord.status_code, 200)
        html = antwoord.get_data(as_text=True)
        self.assertIn("Actueel weer in Brussel", html)
        self.assertIn("12.3", html)
        self.assertIn("Bewolkt", html)
        self.assertIn(f"versie {fa.APP_VERSION}", html)

    @mock.patch.object(fa.requests, "get", side_effect=requests.Timeout("te traag"))
    def test_hoofdpagina_werkt_zonder_weer(self, _nep_get):
        antwoord = self.client.get("/")
        self.assertEqual(antwoord.status_code, 200)
        self.assertIn("konden niet worden opgehaald", antwoord.get_data(as_text=True))

    def test_onbekende_pagina_geeft_404(self):
        self.assertEqual(self.client.get("/bestaat-niet").status_code, 404)


if __name__ == "__main__":
    unittest.main()
