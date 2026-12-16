"""Hulpfunctie voor de unit tests: laadt een app.py onder een eigen modulenaam.

Beide applicaties heten app.py. Door ze elk onder een unieke naam te laden
(flask_app_module / flask_app_login_module) botsen ze niet in dezelfde testrun.
"""
import importlib.util
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent


def laad_app(map_naam: str):
    """Laad REPO/<map_naam>/app.py en geef de module terug."""
    pad = REPO / map_naam / "app.py"
    naam = f"{map_naam}_module"
    if naam in sys.modules:
        return sys.modules[naam]
    spec = importlib.util.spec_from_file_location(naam, pad)
    module = importlib.util.module_from_spec(spec)
    sys.modules[naam] = module          # Flask zoekt hiermee de templates-map
    spec.loader.exec_module(module)
    return module
