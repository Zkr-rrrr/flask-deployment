# Automated Deployment of Flask Applications

Geautomatiseerde, reproduceerbare deployment van twee Flask-applicaties vanuit GitHub
naar een Ubuntu-server in **CML Free**, eerst met een **Python venv** (deel 1) en daarna
met **Docker-containers** (deel 2).

**venv (deel 1) en Docker (deel 2) draaien tegelijk**, elk op eigen poorten:

| Applicatie | Beschrijving | venv: server → extern | Docker: server → container · extern |
|---|---|---|---|
| `flask_app` | Datum, tijd, actueel weer (Open-Meteo API) en kaart van Brussel | 5050 → `<router-IP>:50505` | 5051 → 5050 · `<router-IP>:50506` |
| `flask_app_login` | Signup, login, dashboard, wachtwoord wijzigen, logout (SQLite) | 5555 → `<router-IP>:55555` | 5556 → 5555 · `<router-IP>:55556` |

Beide apps hebben een `/health`-route (JSON met naam, versie en deploymentmodus) die de
scripts gebruiken om te controleren of een deployment gelukt is. De footer van elke pagina
toont het **versienummer**, de **deploymentmodus** (`venv` / `docker`) en de **hostnaam**
(bij Docker de container-ID), zodat een nieuwe versie zichtbaar is.

---

## ▶ Snel starten – zo lanceer je alles

> Alle commando's met `./client/...` voer je uit in **Git Bash op de Windows-pc**, in de map van
> deze repository. Commando's met `sudo`, `ss`, `docker` … voer je uit **op ubuntu-te** (via SSH).

### A. Elke keer dat je begint

1. **VMware** openen → de **CML Free**-VM starten → in de browser naar CML → het lab **starten**.
2. **1 à 2 minuten wachten** tot alle nodes groen zijn en ubuntu-te volledig opgestart is.
3. **Git Bash** openen en naar de repository gaan:
   ```bash
   cd ~/Documents/repositoriy/flask-deployment
   git pull
   ```
4. **Verbinding testen** (SSH naar ubuntu-te via Static PAT, poort **2222**):
   ```bash
   ssh -p 2222 cisco@192.168.45.134
   ```
   - Zonder `-p 2222` kom je op **router-1** (poort 22) in plaats van op de server.
   - Werkt het niet? Console van router-1 → `show ip interface brief` → klopt het IP van
     `Ethernet0/0` nog met `ROUTER_IP` in `client/deploy.conf`?

Na een herstart van het lab komen de apps **vanzelf** terug (systemd-services of Docker
`--restart unless-stopped`). Controle vanaf de pc:

```bash
curl http://192.168.45.134:50505/health   # flask_app       venv
curl http://192.168.45.134:55555/health   # flask_app_login venv
curl http://192.168.45.134:50506/health   # flask_app       Docker
curl http://192.168.45.134:55556/health   # flask_app_login Docker
```
Het veld `"mode"` toont `venv` of `docker`.

### B. Deployen

| Wat | Commando (Git Bash op de pc) | Duur |
|---|---|---|
| Deel 1 – venv (systemd) | `./client/deploy.sh venv` | ± 20–30 s |
| Deel 2 – Docker | `./client/deploy.sh docker` | ± 2 min (eerste keer ± 10 min) |
| Alleen de tests | `./client/test_extern.sh` | ± 10 s |

Elke deploy doet alles zelf: verbinding → code uit GitHub → prep-script → oude versie stoppen →
nieuwe versie starten → interne + externe test. Het log komt in `docs/testresultaten/`.
De twee modi **draaien tegelijk** en raken elkaar niet: venv gebruikt 5050/5555, Docker 5051/5556.
Voer dus beide uit om de vier apps te hebben (`venv` en daarna `docker`).

### C. Van nul beginnen (nieuw lab of nieuwe server)

1. Router-1: configuratie uit [`router/router-1_nat.txt`](router/router-1_nat.txt) plakken → `write memory`.
   De External Connector moet op **System Bridge** staan (niet NAT), anders is de router niet
   bereikbaar vanaf de pc.
2. Nieuw extern IP opzoeken (`show ip interface brief`) en invullen in `client/deploy.conf`.
3. Eenmalig SSH-sleutel + sudo zonder wachtwoord: `./client/setup_ssh.sh`
4. `./client/deploy.sh venv` (en/of `./client/deploy.sh docker`).

### D. Demo: automatisch herstarten na een kill (zonder menselijke tussenkomst)

**venv-modus** (op ubuntu-te):
```bash
systemctl show -p MainPID -p NRestarts flask_app flask_app_login   # PID's noteren
sudo kill -9 $(systemctl show -p MainPID --value flask_app) $(systemctl show -p MainPID --value flask_app_login)
sleep 5
systemctl show -p ActiveState -p MainPID -p NRestarts flask_app flask_app_login   # nieuwe PID's, NRestarts +1
curl -s localhost:5050/health; curl -s localhost:5555/health
```
Dit werkt dankzij `Restart=always` in `/etc/systemd/system/flask_app.service`
(`systemctl cat flask_app`).

**Docker-modus** (op ubuntu-te):
```bash
sudo kill -9 $(sudo docker inspect -f '{{.State.Pid}}' flask-app flask-app-login)
sleep 5
sudo docker ps            # beide containers weer "Up"
sudo docker inspect -f '{{.Name}} herstarts={{.RestartCount}}' flask-app flask-app-login
```

### E. Handige commando's tijdens de demo (op ubuntu-te)

| Wat | venv-modus | Docker-modus |
|---|---|---|
| Draait het? | `systemctl status flask_app` | `sudo docker ps` |
| Welke poort / PID? | `ss -lntp \| grep -E '5050\|5555'` | `sudo docker port flask-app` (→ `0.0.0.0:5051`) |
| Logs | `tail -f ~/flask_deploy/logs/flask_app.log` · `journalctl -u flask_app` | `sudo docker logs -f flask-app` |
| Eén app stoppen | `sudo systemctl stop flask_app` (een `kill` helpt niet: systemd herstart hem) | `sudo docker stop flask-app` |
| Weer starten | `sudo systemctl start flask_app` | `sudo docker start flask-app` |
| Database bekijken | `sqlite3 -header -column ~/flask_deploy/data/login.db "SELECT id, username, account_created, num_logins FROM users;"` | `sudo docker exec flask-app-login python -c "import sqlite3; [print(r) for r in sqlite3.connect('/data/login.db').execute('SELECT id, username, num_logins FROM users')]"` |
| Welke versie draait? | `git -C ~/flask_deploy/repo log -1 --oneline` | `sudo docker images flask-app` (tag = commit-ID) |

Namen: **systemd-services** `flask_app` / `flask_app_login` (underscore),
**Docker-containers en images** `flask-app` / `flask-app-login` (streepje),
volume `flask-login-data`.

### F. Alles stoppen

```bash
bash ~/flask_deploy/repo/scripts/stop_venv_apps.sh          # venv-services stoppen en uitschakelen
sudo docker rm -f flask-app flask-app-login                  # Docker-containers verwijderen
```

---

## Netwerktopologie (CML Free)

```
 Windows-pc (beheerstation, Git Bash)  192.168.45.1 (VMnet8)
        │  VMware NAT-netwerk 192.168.45.0/24  (CML Free VM = 192.168.45.128)
 External Connector (System Bridge)
        │
 router-1  E0/0  DHCP 192.168.45.x   ip nat outside
           E0/1  10.123.0.1/24       ip nat inside
        │
 SW2 10.123.0.251
   ├── server-1  10.123.0.252  (Tiny Core)
   ├── client-1  10.123.0.253  (Alpine - interne testclient)
   └── ubuntu-te 10.123.0.254  (Flask / Docker server)
```

Router-configuratie: [`router/router-1_nat.txt`](router/router-1_nat.txt) ·
CML-lab (importeerbaar): [`cml/Flask_Deployment_CML_lab.yaml`](cml/Flask_Deployment_CML_lab.yaml)

| NAT-regel | Doel |
|---|---|
| `ip nat inside source list NAT_INSIDE interface Ethernet0/0 overload` | **Dynamic NAT (PAT)**: interne hosts naar internet (apt, pip, GitHub, Docker Hub, weer-API) |
| `... static tcp 10.123.0.254 22 interface Ethernet0/0 2222` | SSH naar ubuntu-te voor de automatisering |
| `... static tcp 10.123.0.254 5050 interface Ethernet0/0 50505` | flask_app (5050 is gereserveerd in CML) |
| `... static tcp 10.123.0.254 5555 interface Ethernet0/0 55555` | flask_app_login (venv) |
| `... static tcp 10.123.0.254 5051 interface Ethernet0/0 50506` | flask-app (Docker, container 5050) |
| `... static tcp 10.123.0.254 5556 interface Ethernet0/0 55556` | flask-app-login (Docker, container 5555) |
| `... static tcp 10.123.0.254 8080 interface Ethernet0/0 8080` | Jenkins-webinterface (CI/CD) |

---

## Structuur van de repository

```
flask-deployment/
├── README.md
├── requirements.txt            # gecombineerde dependencies voor de gedeelde venv (deel 1)
├── .gitignore / .gitattributes # venv, logs, db niet in git; scripts altijd met LF
├── flask_app/
│   ├── app.py, requirements.txt, templates/
│   ├── Dockerfile              # deel 2
│   └── .dockerignore
├── flask_app_login/
│   ├── app.py, requirements.txt, templates/
│   ├── Dockerfile              # deel 2 (volume /data voor login.db)
│   └── .dockerignore
├── scripts/                    # draaien OP DE SERVER (ubuntu-te)
│   ├── prep_venv.sh            # deel 1: pakketten, folders, venv, dependencies
│   ├── deploy_venv_apps.sh     # deel 1: oude versie stoppen, beide apps als systemd-service starten
│   ├── stop_venv_apps.sh
│   ├── prep_docker.sh          # deel 2: folders, Docker installeren/activeren/testen
│   ├── deploy_docker_apps.sh   # deel 2: build, oude containers vervangen, nieuwe starten
│   ├── test_intern.sh          # interne end-to-end test
│   └── unit_tests.sh           # unit tests vóór elke deployment (stopt bij een fout)
├── tests/                      # unit tests (Python unittest)
│   ├── test_flask_app.py       # weer-functies (met nep-API) + routes
│   ├── test_flask_app_login.py # signup, login, hash, logout, wachtwoord wijzigen
│   └── helpers.py
├── client/                     # draaien OP DE WINDOWS-PC (Git Bash)
│   ├── deploy.conf             # router-IP, poorten, repo-URL
│   ├── setup_ssh.sh            # eenmalig: SSH-sleutel + sudo zonder wachtwoord
│   ├── deploy.sh               # ./client/deploy.sh venv|docker  (volledige automatisering)
│   └── test_extern.sh          # externe end-to-end test (incl. signup/login)
├── router/router-1_nat.txt
├── cml/Flask_Deployment_CML_lab.yaml
└── docs/
    ├── TESTS.md                # testprocedure en resultaten
    ├── REFLECTIE.md            # antwoorden op de reflectievragen
    └── testresultaten/         # logs die de scripts automatisch aanmaken
```

Op de server komt alles in `~/flask_deploy/`:

```
~/flask_deploy/
├── repo/        # git clone van deze repository (laatste versie)
├── venv/        # Python virtual environment (BUITEN de repository)
├── logs/        # flask_app.log, flask_app_login.log (venv-modus)
├── run/         # PID-bestanden (venv-modus)
├── data/        # login.db (venv-modus)
└── secret_key   # sleutel voor Flask-sessies (eenmalig gegenereerd)
```

---

## 0. Lokaal testen (Windows-pc)

```bash
python -m venv .venv
.venv\Scripts\activate            # Git Bash: source .venv/Scripts/activate
pip install -r requirements.txt
cd flask_app && python app.py     # http://127.0.0.1:5050
cd flask_app_login && python app.py   # http://127.0.0.1:5555 (tweede terminal)
```

Of met Docker (als Docker Desktop geïnstalleerd is):

```bash
docker build -t flask-app flask_app
docker build -t flask-app-login flask_app_login
docker run -d --name flask-app -p 5050:5050 flask-app
docker run -d --name flask-app-login -p 5555:5555 -v flask-login-data:/data flask-app-login
```

---

## 1. Voorbereiding (één keer)

1. **CML Free**: lab importeren (`cml/Flask_Deployment_CML_lab.yaml`) of op een bestaand lab de
   configuratie uit `router/router-1_nat.txt` plakken in de console van router-1 → `write memory`.
2. **Extern IP van router-1** opzoeken: `show ip interface brief` → IP van `Ethernet0/0`.
   Vul het in in `client/deploy.conf` (`ROUTER_IP=...`) of geef het mee als argument.
3. **Internettoegang van ubuntu-te** testen (console van ubuntu-te): `ping -c 3 8.8.8.8`.
4. **SSH-toegang** vanaf de pc instellen (Git Bash, in de map van de repository):

   ```bash
   ./client/setup_ssh.sh            # vraagt 2x het wachtwoord 'cisco', daarna nooit meer
   ```

   Dit plaatst de SSH-sleutel van de pc op ubuntu-te en zet `sudo` zonder wachtwoord aan
   (enkel voor dit lab), zodat de deployment geen manuele tussenstappen meer heeft.

---

## 2. Deel 1 – Deployment met Python venv

```bash
./client/deploy.sh venv
```

Wat er automatisch gebeurt (vanaf de pc, via SSH op `<router-IP>:2222`):

1. **laatste versie ophalen** uit GitHub → `~/flask_deploy/repo` (`git clone` of `fetch` + `reset --hard`)
2. **prep-script** `scripts/prep_venv.sh`: git/python3/python3-venv installeren indien nodig,
   folders aanmaken, venv aanmaken in `~/flask_deploy/venv`, `pip install -r requirements.txt`, controle
3. **beide apps starten** met `scripts/deploy_venv_apps.sh`: vorige versie stoppen, per app een
   systemd-service schrijven (`/etc/systemd/system/<app>.service`, `ExecStart=.../venv/bin/python app.py`,
   `Restart=always`, uitvoer naar het logbestand), `systemctl enable` + `restart`, wachten tot `/health` antwoordt.
   Gevolg: de apps starten opnieuw na een `kill`, na het sluiten van SSH en na een reboot.
4. **interne test** op de server en **externe test** vanaf de pc

Handmatig op de server (ter controle):

```bash
ss -lntp | grep -E ':(5050|5555)'
systemctl status flask_app flask_app_login
tail -f ~/flask_deploy/logs/flask_app.log
bash ~/flask_deploy/repo/scripts/stop_venv_apps.sh
```

---

## 3. Deel 2 – Deployment met Docker

```bash
./client/deploy.sh docker
```

1. **prep-script** `scripts/prep_docker.sh` (via SSH uitgevoerd): folders, Docker installeren indien
   nodig, `systemctl enable --now docker`, controle met `docker info` en `docker run --rm hello-world`
2. **laatste versie ophalen** uit GitHub
3. `scripts/deploy_docker_apps.sh`:
   - de venv-versies uit deel 1 blijven draaien (Docker gebruikt hostpoorten 5051/5556)
   - **images bouwen**: `flask-app:latest` en `flask-app-login:latest` (+ tag met de git-commit)
   - **vorige containers stoppen en verwijderen**
   - **nieuwe containers starten** met port mapping en `--restart unless-stopped`:
     ```bash
     docker run -d --name flask-app       --restart unless-stopped -p 5051:5050 flask-app:latest
     docker run -d --name flask-app-login --restart unless-stopped -p 5556:5555 \
                -v flask-login-data:/data flask-app-login:latest
     ```
   - controle via `/health`, oude image-lagen opruimen

Containerbeheer op de server:

```bash
sudo docker ps
sudo docker logs -f flask-app
sudo docker container port flask-app-login
sudo docker images | grep flask
```

### Nieuwe versie deployen (end-to-end)

```bash
# 1. wijziging maken, bv. in flask_app/app.py:  APP_VERSION = "1.1"
git commit -am "flask_app versie 1.1" && git push
# 2. opnieuw deployen
./client/deploy.sh docker
# 3. controleren: footer en /health tonen versie 1.1
curl http://<router-IP>:50506/health
```

Accounts in `flask_app_login` blijven bewaard, omdat `login.db` in het Docker-volume
`flask-login-data` staat en niet in de container.

---

## 4. Testen

| Waar | Commando |
|---|---|
| Server (ubuntu-te) | `bash ~/flask_deploy/repo/scripts/test_intern.sh` |
| Interne client (client-1, Alpine) | `wget -qO- http://10.123.0.254:5050/health` · `lynx http://10.123.0.254:5555` |
| Extern (Windows-pc) | `./client/test_extern.sh` (beide modi) of in de browser `http://<router-IP>:50505`, `:55555` (venv), `:50506`, `:55556` (Docker) |
| Router-1 | `show ip nat translations` · `show ip nat statistics` |

### Unit tests (Python `unittest`)

De testpiramide: de meeste tests zijn **unit tests**. Ze testen kleine stukjes code (functies,
routes) zonder echte server, zonder internet en met een tijdelijke database.

| Bestand | Wat wordt getest |
|---|---|
| `tests/test_flask_app.py` (8 tests) | `beschrijf_weer()`, `haal_weer_op()` met een **nep-API** (`unittest.mock`), `/health`, hoofdpagina, 404 |
| `tests/test_flask_app_login.py` (13 tests) | tabel `users`, signup, **wachtwoord gehasht**, dubbele gebruiker, te kort wachtwoord, geldige/ongeldige login, dashboard vraagt login, logout, wachtwoord wijzigen |

```bash
# lokaal of op de server, in de map van de repository, met Flask geïnstalleerd
python -m unittest discover -s tests -v          # 21 tests -> OK
python -m unittest tests/test_flask_app_login.py # één bestand
# op de server (gebruikt de venv, of anders een tijdelijke container)
bash ~/flask_deploy/repo/scripts/unit_tests.sh
```
Uitvoer: één `.` per geslaagde test, `F` bij een fout, `E` bij een crash.

**CI in de deployment:** `client/deploy.sh` voert `scripts/unit_tests.sh` uit **vóór** de apps
gestart of de images gebouwd worden. Faalt één test, dan stopt de deployment (`set -e`) en blijft
de vorige versie draaien.

### CI/CD-pipeline met Jenkins

Jenkins draait als container **`jenkins`** op ubuntu-te (`--restart unless-stopped`, gegevens in
volume `jenkins_home`). De stappen staan in de **`Jenkinsfile`** van deze repo:

`Checkout → Unit tests → Build images → Deploy → Test`

| | |
|---|---|
| Webinterface (vanaf de pc) | **`http://<router-IP>:8080`** (router-1: Static PAT 8080 → 10.123.0.254:8080 → container 8080) |
| Intern | `http://10.123.0.254:8080` |
| Job | `flask-deployment` (wordt automatisch aangemaakt, haalt de Jenkinsfile van GitHub) |
| Starten | knop **Build Now**, of automatisch: Jenkins controleert GitHub elke 2 minuten (*pollSCM*) |
| Resultaat | **Stage View**: één kolom per stap, groen = OK, rood = fout · **Console Output** = volledig log |
| Deploy | dezelfde containers als deel 2: `flask-app` (5051 → extern 50506), `flask-app-login` (5556 → extern 55556) |

```bash
# installeren / opnieuw starten (op ubuntu-te)
bash ~/flask_deploy/repo/scripts/install_jenkins.sh
# eerste keer: wachtwoord om Jenkins te ontgrendelen
sudo docker exec jenkins cat /var/jenkins_home/secrets/initialAdminPassword
# status en log
sudo docker ps --filter name=jenkins
sudo docker logs --tail 30 jenkins
```
Eerste keer in de browser: wachtwoord plakken → **Select plugins to install** → **None** → **Install**
(de nodige plugins zitten al in het image) → eigen admin-account aanmaken → *Save and Finish*.

Faalt een stap (bv. een unit test), dan wordt die stap **rood** en stopt de pipeline: de vorige
containers blijven draaien.

Uitgebreide procedure en resultaten: [`docs/TESTS.md`](docs/TESTS.md).
Reflectievragen: [`docs/REFLECTIE.md`](docs/REFLECTIE.md).

---

## Problemen oplossen

| Probleem | Oplossing |
|---|---|
| `Geen SSH zonder wachtwoord` | `./client/setup_ssh.sh <router-IP>` (opnieuw na het herbouwen van ubuntu-te) |
| Timeout op `<router-IP>:2222` | NAT-regels op router-1 controleren (`show run \| i nat`), extern IP gewijzigd (DHCP)? |
| `pip`/`apt`/`docker pull` faalt | Internet via NAT: op ubuntu-te `ping 8.8.8.8`, op router-1 `show ip nat translations` |
| Poort bezet | venv = 5050/5555, Docker = 5051/5556; controleer met `ss -lntp \| grep -E '505|555'` |
| Weer niet beschikbaar | De server heeft geen internet of DNS; de rest van de pagina werkt wel |

> Flask draait hier met de ingebouwde ontwikkelserver: prima voor het lab, niet voor productie
> (daar gebruik je bv. gunicorn achter een reverse proxy).
