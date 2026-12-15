# Testprocedure en testresultaten

De scripts bewaren hun uitvoer automatisch in [`testresultaten/`](testresultaten/):
`deploy_venv_*.log`, `deploy_docker_*.log` en `test_extern_*.log`.
Vul de tabellen hieronder aan met wat je tijdens de demo ziet (✅ / ❌ + opmerking).

Router-IP tijdens de test: `________________` · Datum: `____________`

---

## 0. Lokale test (Windows-pc) – uitgevoerd op 15-12-2026

Beide apps lokaal gestart in een venv, daarna `client/test_extern.sh` tegen `127.0.0.1`:

```
--- Static PAT
  [OK]   HTTP 127.0.0.1:5050 (/health)   {"app":"flask_app","status":"ok","version":"1.0"}
  [OK]   HTTP 127.0.0.1:5555 (/health)   {"app":"flask_app_login","status":"ok","version":"1.0"}
--- flask_app
  [OK]   hoofdpagina geladen
  [OK]   weergegevens opgehaald
--- flask_app_login: signup -> login -> dashboard -> logout
  [OK]   signup-pagina
  [OK]   account aanmaken
  [OK]   inloggen en dashboard tonen
  [OK]   foutief wachtwoord wordt geweigerd
  [OK]   uitloggen
```
(De SSH-test faalde lokaal, zoals verwacht: er is geen CML-server op 127.0.0.1.)

---

## 1. Netwerk (router-1)

| Test | Commando | Verwacht | Resultaat |
|---|---|---|---|
| Extern IP | `show ip interface brief` | E0/0 heeft een DHCP-adres | |
| Default route | `show ip route` | `S* 0.0.0.0/0` via DHCP-gateway | |
| NAT-regels | `show running-config \| include nat` | overload + 3 static (2222, 50505, 55555) | |
| Internet vanaf ubuntu-te | `ping -c 3 8.8.8.8` (op ubuntu-te) | 0% packet loss | |
| Dynamische vertaling | `show ip nat translations` na de ping | `icmp <extern-IP>:x 10.123.0.254:x` | |
| Statische vertaling | `show ip nat translations` na test vanaf pc | `tcp <extern-IP>:50505 10.123.0.254:5050` | |

## 2. Deel 1 – venv

| Test | Commando | Verwacht | Resultaat |
|---|---|---|---|
| Prep-script | `./client/deploy.sh venv` (stap prep) | Flask- en requests-versie getoond | |
| Prep-script opnieuw (idempotent) | `bash ~/flask_deploy/repo/scripts/prep_venv.sh` | "venv bestaat al", geen fouten | |
| Apps actief | `ss -lntp \| grep -E ':(5050\|5555)'` | 2× `python` LISTEN | |
| Intern (server) | `scripts/test_intern.sh` | alle checks OK, mode `venv` | |
| Intern (client-1) | `wget -qO- http://10.123.0.254:5555/health` | JSON met `"mode":"venv"` | |
| Extern | `./client/test_extern.sh` | alle checks OK | |
| Browser | `http://<router-IP>:50505` en `:55555` | pagina's + footer "deployment: venv" | |
| Tweede deployment | `./client/deploy.sh venv` opnieuw | oude PID gestopt, nieuwe gestart | |

## 3. Deel 2 – Docker

| Test | Commando | Verwacht | Resultaat |
|---|---|---|---|
| Prep-script | `./client/deploy.sh docker` (stap prep) | service active/enabled, hello-world OK | |
| Images | `sudo docker images \| grep flask` | `flask-app`, `flask-app-login` (latest + commit) | |
| Containers | `sudo docker ps` | 2 containers `Up`, `0.0.0.0:5050->5050/tcp`, `0.0.0.0:5555->5555/tcp` | |
| Port mapping | `sudo docker container port flask-app` | `5050/tcp -> 0.0.0.0:5050` | |
| Intern | `scripts/test_intern.sh` | alle checks OK, mode `docker` | |
| Extern | `./client/test_extern.sh` | alle checks OK, host = container-ID | |
| Persistente accounts | account aanmaken → `deploy.sh docker` → inloggen | login werkt nog (volume) | |
| Herstart server | `sudo reboot` → `sudo docker ps` | containers starten automatisch (restart policy) | |

## 4. Gewijzigde app opnieuw deployen (deel 2, stap 6)

1. In `flask_app/app.py`: `APP_VERSION = "1.0"` → `"1.1"` (en bv. een tekst in `templates/index.html`).
2. `git commit -am "flask_app versie 1.1" && git push`
3. `./client/deploy.sh docker`

| Controle | Verwacht | Resultaat |
|---|---|---|
| Uitvoer "versie:" bij ophalen | nieuwe commit-hash en boodschap | |
| `curl http://<router-IP>:50505/health` | `"version":"1.1"` | |
| `sudo docker images flask-app` | nieuwe tag met de nieuwe commit | |
| Footer van de pagina | "versie 1.1 · deployment: docker" | |

## 5. Conclusie

_(Kort: wat werkte, welke problemen kwam je tegen en hoe heb je ze opgelost?)_
