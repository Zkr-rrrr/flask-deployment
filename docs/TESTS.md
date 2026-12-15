# Testprocedure en testresultaten

Omgeving: **CML Free 2.10** in VMware Workstation (NAT-netwerk VMnet8 192.168.45.0/24).
Beheerstation: Windows-pc (192.168.45.1, Git Bash). Server: ubuntu-te (Ubuntu 24.04.4 LTS).
Datum: **15-12-2026** · extern IP router-1: **192.168.45.134**

De scripts bewaren hun volledige uitvoer automatisch in [`testresultaten/`](testresultaten/)
(`deploy_venv_*.log`, `deploy_docker_*.log`, `test_extern_*.log`).

---

## 1. Netwerk (router-1)

| Test | Commando | Resultaat |
|---|---|---|
| Extern IP | `show ip interface brief` | ✅ Ethernet0/0 `192.168.45.134` (DHCP via External Connector, **System Bridge**) |
| NAT-regels | `show ip nat translations` | ✅ static `2222→22`, `50505→5050`, `55555→5555` naar 10.123.0.254 |
| Dynamic NAT (PAT) | `ping 8.8.8.8` op ubuntu-te | ✅ 0% packet loss (± 10 ms) |
| DNS | `getent hosts github.com` op ubuntu-te | ✅ |
| Static PAT SSH | pc → `192.168.45.134:2222` | ✅ banner `OpenSSH_9.6p1 Ubuntu` (ubuntu-te, niet router-1) |

**Probleem en oplossing**: in het oorspronkelijke lab stond ext-conn-1 in **NAT-modus**. router-1 kreeg
dan `192.168.255.225`, een netwerk dat alleen binnen de CML-VM bestaat: de pc kon de Static PAT-poorten
niet bereiken (timeouts). Na het omzetten van ext-conn-1 naar **System Bridge** kreeg router-1
`192.168.45.134` op hetzelfde VMware-netwerk als de pc. Daarnaast verwijderd: een 1:1 static NAT
(`10.123.0.254 → 192.168.255.81`) die conflicteerde met de Static PAT-regels, en een NAT-regel die
naar een onbestaande ACL `NAT_INSIDE` verwees.

## 2. Deel 1 – venv (`./client/deploy.sh venv`, 27 s)

| Test | Resultaat |
|---|---|
| Laatste versie ophalen | ✅ `git clone` naar `~/flask_deploy/repo` |
| Prep-script | ✅ venv in `~/flask_deploy/venv`, Flask 3.1.3, requests 2.34.2 |
| Apps actief | ✅ 2× `python` LISTEN op 0.0.0.0:5050 en 0.0.0.0:5555 (PID-bestanden in `~/flask_deploy/run`) |
| SQLite-controle | ✅ `login.db`: tabel `users` OK |
| Interne test (server) | ✅ **7/7** – `/health` → `"mode":"venv"` |
| Externe test (pc) | ✅ **10/10** – incl. signup → login → dashboard → fout wachtwoord geweigerd → logout |

## 3. Deel 2 – Docker (`./client/deploy.sh docker`)

| Test | Resultaat |
|---|---|
| Prep-script | ✅ Docker 29.1.3 geïnstalleerd (docker.io + docker-buildx), service `active / enabled`, `hello-world` OK |
| Images | ✅ `flask-app` en `flask-app-login`, tags `latest` + git-commit |
| Containers | ✅ `0.0.0.0:5050->5050/tcp`, `0.0.0.0:5555->5555/tcp`, `--restart unless-stopped` |
| venv-versie gestopt | ✅ automatisch, om de poorten vrij te maken |
| Interne test (server) | ✅ **7/7** – `/health` → `"mode":"docker"` |
| Externe test (pc) | ✅ **10/10** – footer toont container-ID als hostnaam |
| Persistente accounts | ✅ account `test_172750` (aangemaakt vóór de nieuwe deployment) bestaat nog na het vervangen van de container (volume `flask-login-data`) |

**Probleem en oplossing**: Docker was niet geïnstalleerd (cloud-init van het lab had het niet gedaan)
en de root-schijf van ubuntu-te is klein (2,9 GB). De eerste installatie duurde ± 10 min (download
± 150 KB/s). Docker 29 bewaart images standaard in de containerd image store
(`/var/lib/containerd`, root-schijf) ondanks `data-root`, waardoor `/` tot 94 % vol liep.
Oplossing in `prep_docker.sh`: `"features": {"containerd-snapshotter": false}` in
`/etc/docker/daemon.json` (overlay2 echt op `/data/docker`) en `apt-get clean`.
Na de aanpassing: storage `overlay2` in `/data/docker`, root-schijf terug naar 80 % (607 MB vrij),
`/var/lib/containerd` 1 MB. Opnieuw gedeployed in 97 s: intern 7/7, extern 10/10, accounts behouden.

## 4. Gewijzigde app opnieuw deployen

1. `flask_app/app.py`: `APP_VERSION = "1.0"` → `"1.1"` en nieuwe ondertitel in `templates/index.html`
2. `git commit -am "flask_app versie 1.1 ..." && git push` → commit `584b3a5`
3. `./client/deploy.sh docker` (119 s, Docker was al aanwezig)

| Controle | Resultaat |
|---|---|
| Ophalen toont nieuwe commit | ✅ `versie: 584b3a5 - flask_app versie 1.1` |
| Nieuw image | ✅ `flask-app:584b3a5` gebouwd, vorige container gestopt en verwijderd |
| `/health` vóór / na | ✅ `"version":"1.0"` → `"version":"1.1"` |
| Pagina | ✅ footer "versie 1.1 · deployment: docker", nieuwe ondertitel zichtbaar |
| flask_app_login | ✅ ongewijzigd `1.0`, accounts behouden |

## 5. Interne client (client-1, Alpine 10.123.0.253) – CML-console

| Commando | Verwacht | Resultaat |
|---|---|---|
| `wget -qO- http://10.123.0.254:5050/health` | JSON met `"mode":"docker"` | ✅ `{"app":"flask_app","mode":"docker","status":"ok","version":"1.1"}` |
| `wget -qO- http://10.123.0.254:5555/health` | JSON met `"mode":"docker"` | ✅ `{"app":"flask_app_login","mode":"docker","status":"ok","version":"1.0"}` |
| `lynx http://10.123.0.254:5555` | loginpagina | |

## 6. Automatisch herstarten na een kill (zonder menselijke tussenkomst)

### 6a. venv – systemd-services met `Restart=always`

`deploy_venv_apps.sh` maakt van elke app een systemd-service (`/etc/systemd/system/flask_app.service`
en `flask_app_login.service`) met `Restart=always`, `RestartSec=2`, `StartLimitIntervalSec=0`, en `enable`.

Test op ubuntu-te: `sudo kill -9` op beide venv-processen (PID 10084 en 10253).

| Controle | Resultaat |
|---|---|
| 1 s na de kill | ✅ app onbereikbaar (HTTP `000`) – het proces is echt dood |
| 5 s na de kill | ✅ nieuwe PID's 10479 en 10480, `ActiveState=active`, `NRestarts=1` |
| `/health` intern en extern (`:50505`, `:55555`) | ✅ beide antwoorden opnieuw, `"mode":"venv"` |
| `journalctl -u flask_app` | ✅ `Main process exited, code=killed, status=9/KILL` → `Scheduled restart job` → `Started` |

Bewust stoppen: `scripts/stop_venv_apps.sh` (`systemctl disable --now`).
Na een reboot starten beide services automatisch (`WantedBy=multi-user.target`).

### 6b. Docker – restart policy

Op ubuntu-te: `sudo pkill -9 -f "^python app.py"` (alle Flask-processen in de containers gekild).

| Controle | Resultaat |
|---|---|
| Na ± 5 s | ✅ nieuwe PID's, beide containers `running`, `RestartCount` +1 |
| `/health` op 5050 en 5555 | ✅ beide antwoorden opnieuw |

Verklaring: `docker run --restart unless-stopped`. Stopt het hoofdproces van de container (crash of
`kill`), dan start de Docker-daemon de container automatisch opnieuw, ook na een reboot (service
`enabled`). Een bewuste `docker stop`/`docker kill` wordt gerespecteerd en niet herstart.

## 7. Conclusie

Beide applicaties worden volledig automatisch en reproduceerbaar vanuit GitHub gedeployed met
één commando vanaf de pc, zowel in een Python venv als in Docker-containers. Ze zijn intern en
extern (via Static PAT) bereikbaar, en een gewijzigde versie wordt na een `git push` met één
nieuwe deployment live gezet. De grootste problemen zaten niet in de applicaties maar in de
omgeving: het externe netwerk van CML (NAT- vs. bridge-modus) en de beperkte schijfruimte van de server.
