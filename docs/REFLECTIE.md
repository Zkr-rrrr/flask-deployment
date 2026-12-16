# Afsluitende reflectievragen

## 1. Wat zijn de verschillen tussen een virtual environment en een container? (isolatie)

Een **Python venv** is gewoon een map met een eigen Python-interpreter (een link naar de Python
van het systeem) en eigen Python-pakketten. Ze isoleert **alleen de Python-dependencies**: twee
projecten kunnen bv. een andere Flask-versie gebruiken. Al de rest wordt gedeeld met de server:
het besturingssysteem, de Python-versie zelf, systeembibliotheken, het bestandssysteem, de
processen en het netwerk. De app draait als gewoon proces (`nohup python app.py &`) en luistert
rechtstreeks op een poort van de server. Een venv is ook geen "draaiende" omgeving: `activate`
past alleen de shell aan.

Een **Docker-container** verpakt de **volledige runtime**: een eigen (slim) Linux-bestandssysteem,
de Python-versie, alle bibliotheken, de dependencies en de code zitten in het image. Bij het starten
krijgt de container eigen namespaces (processen, netwerk, bestandssysteem, hostnaam) en cgroups
(CPU/geheugen). De app ziet alleen haar eigen processen en heeft een eigen IP in het Docker-netwerk;
naar buiten is ze enkel bereikbaar via een port mapping (`-p 5050:5050`).

| | venv | container |
|---|---|---|
| Wat is geïsoleerd | Python-pakketten | bestandssysteem, processen, netwerk, dependencies, Python-versie |
| Afhankelijk van de server | Python-versie, OS-pakketten | enkel de Docker Engine (en de kernel) |
| Starten / stoppen | `nohup ... &` / `kill PID` | `docker run -d` / `docker stop` |
| Logs | omleiden naar een bestand | `docker logs` |
| Netwerk | luistert rechtstreeks op de serverpoort | eigen netwerk + port mapping |

## 2. Welke voordelen biedt Docker voor een reproduceerbare deployment?

- **Hetzelfde image overal**: wat op de pc werkt, werkt identiek op ubuntu-te, omdat de Python-versie
  (`python:3.12-slim`) en alle dependencies in het image vastliggen. Geen "bij mij werkt het wel".
- **De Dockerfile is documentatie en automatisering tegelijk**: de volledige installatie staat
  in code en zit mee in GitHub.
- **Minder vereisten op de server**: alleen Docker; geen python3-venv, pip of juiste Python-versie.
- **Eenvoudig vervangen en terugrollen**: oude container stoppen, nieuwe starten. Elk image krijgt
  ook een tag met de git-commit, zodat je naar een vorige versie kunt terugkeren.
- **Beheer is ingebouwd**: `--restart unless-stopped` start de apps na een reboot automatisch,
  `docker logs`/`ps`/`stats` voor monitoring. Bij de venv moet je zelf PID-bestanden, logs en
  herstarts regelen.
- **Gescheiden data**: `login.db` staat in een volume, zodat een nieuwe deployment geen accounts wist.
- **Snelle rebuilds** dankzij de layer cache (eerst `requirements.txt`, daarna de code).

## 3. Welke software moet op de Linux-server geïnstalleerd zijn?

| | Deel 1 – venv | Deel 2 – Docker |
|---|---|---|
| Altijd | OpenSSH-server (voor de automatisering), git, curl | OpenSSH-server, git, curl |
| Specifiek | `python3`, `python3-venv`, `python3-pip`; daarna in de venv: Flask, requests (`requirements.txt`) | Docker Engine (`docker-ce` of `docker.io`) + containerd, service enabled en gestart |
| Niet nodig | Docker | Python, pip, Flask (die zitten in het image) |

Daarnaast heeft de server **internettoegang** nodig (Dynamic NAT/PAT op router-1) voor apt, pip,
GitHub en Docker Hub, en gebruikt flask_app internet voor de weer-API. De prep-scripts controleren
dit en installeren wat ontbreekt.

## 4. Hoe verloopt het netwerkverkeer van een externe client tot de Flask-applicatie in een container?

Voorbeeld: de browser op de pc opent `http://<router-IP>:50506` (Docker-versie van flask_app;
de venv-versie draait tegelijk op `:50505`).

1. **Externe client → router-1**: TCP-pakket naar `<router-IP>:50506` (extern adres op Ethernet0/0,
   via de External Connector / System Bridge).
2. **router-1 – Static PAT**: de regel
   `ip nat inside source static tcp 10.123.0.254 5051 interface Ethernet0/0 50506` vertaalt de
   bestemming naar `10.123.0.254:5051` (`ip nat outside` → `ip nat inside`). Het pakket gaat via
   Ethernet0/1 en SW2 naar ubuntu-te.
3. **Serverpoort – ubuntu-te:5051**: Docker heeft voor `-p 5051:5050` NAT-regels (iptables DNAT)
   aangemaakt en docker-proxy luistert op poort 5051 van de server.
4. **Containerpoort**: het verkeer wordt doorgestuurd via de bridge `docker0` naar het interne
   IP van de container (bv. `172.17.0.2:5050`).
5. **Flask**: de app luistert in de container op `0.0.0.0:5050` en beantwoordt het verzoek.

Het antwoord volgt dezelfde weg terug; router-1 vertaalt het bronadres opnieuw naar
`<router-IP>:50506` (zichtbaar met `show ip nat translations`).

```
pc ──► router-1 :50506 ──(Static PAT)──► 10.123.0.254:5051 ──(Docker -p 5051:5050)──► container :5050 ──► Flask
```

Bij de venv-versie (`:50505 → 10.123.0.254:5050`) valt stap 4 weg: Flask luistert rechtstreeks op
poort 5050 van de server. Voor flask_app_login: Docker `55556 → 5556 → 5555`, venv `55555 → 5555`.

## 5. Welke deploymentmethode is het meest geschikt om meerdere applicaties op verschillende servers te deployen?

**Docker (containers)**, eventueel aangestuurd door een tool voor automatisering of orkestratie:

- Eén image per app werkt op elke server met Docker, ongeacht de Python-versie of de pakketten
  daar. Apps met tegenstrijdige dependencies kunnen naast elkaar draaien.
- De images bouw je één keer en zet je in een **registry** (Docker Hub, GitHub Container Registry).
  Servers hoeven dan alleen `docker pull` + `docker run` te doen in plaats van zelf te bouwen.
- Met **Docker Compose** beschrijf je meerdere apps (poorten, volumes, netwerken) in één bestand.
  Met **Ansible** (of een CI/CD-pipeline zoals GitHub Actions) voer je dezelfde deployment
  tegelijk uit op veel servers. Bij heel veel servers neemt een orkestrator zoals **Kubernetes**
  de planning, schaling, health checks en rolling updates over.
- Een venv-deployment schaalt slecht: elke server moet de juiste Python-versie en pakketten hebben,
  en je moet zelf processen, logs, herstarts en poortconflicten beheren.

De venv-aanpak blijft wel nuttig voor ontwikkeling en snelle tests op één machine.
