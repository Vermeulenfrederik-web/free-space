<p align="center"><img src="docs/banner.png" alt="Free Space" width="100%"></p>

# Free Space

**Nederlands** · [English below](#english)

Free Space is een gratis catalogus van al je schijven, SD-kaarten en projecten. Je zoekt en bladert door alles wat je ooit hebt opgenomen, ook als de schijf in de kast ligt. Gemaakt door een videomaker, voor videomakers en fotografen. Je gebruikt het alleen, of je deelt één catalogus met je hele team.

## Wat het doet

- **Alles terugvinden.** Elke schijf, kaart en map in één catalogus. Zoeken op naam, bladeren in kolommen zoals in de Finder.
- **SD- en CF-kaarten veilig binnenhalen.** Steek een kaart in, kies "Nieuw project", en de bestanden worden gekopieerd en gecontroleerd met een controlegetal (MD5), met een MHL-rapport erbij. Je ziet per bestand of het al ergens anders staat.
- **Sterren uit de camera.** Foto's die je in de camera een rating gaf (zoals Lightroom ze leest), kan je filteren bij het binnenhalen.
- **Miniaturen**, ook van RAW-foto's en ProRes (via de Mac).
- **Dubbels vinden**, **waar past een project?**, **bijna volle schijven**, **bewaartermijn per project**, favorieten en tags.
- **Werkt offline.** De Mac-app houdt een kopie bij en geeft wijzigingen door zodra er weer verbinding is.

Alles wat Free Space kan en hoe je het gebruikt, staat in de **[Handleiding](HANDLEIDING.md)**.

## Alleen of met je team

Free Space groeit mee met hoe je werkt:

- **Solo maker.** Installeer de Mac-app en je bent klaar. Je catalogus staat op je eigen Mac. Je hebt geen server, account of internet nodig.
- **Met een team.** Verbind de app met een **Home Assistant-server** of met een **eigen server** (Synology, QNAP, Unraid of Linux met Docker). Dan werkt iedereen in dezelfde catalogus:
  - wat een collega inleest, zie jij ook;
  - je ziet wie er online is;
  - collega's zonder Mac zoeken mee via de webpagina, ook op Windows of hun telefoon.
- **Onderweg.** Ben je niet op kantoor, dan werkt de Mac-app gewoon verder met een eigen kopie. Zodra je terug verbonden bent, worden je wijzigingen doorgestuurd.

Je kan klein beginnen en later een server toevoegen. Je hoeft niets opnieuw in te lezen.

**Bij een team aansluiten gaat in een halve minuut.** De eerste keer dat je Free Space opent, kies je "Aansluiten bij een team". De app zoekt zelf Home Assistant of de server op het netwerk, en neemt de instellingen van het team over: hoe projectmappen heten en welke mappen erin zitten. Een collega kan je ook uitnodigen met een link (menu Free Space › Collega uitnodigen).

## Downloaden

Ga naar **[Releases](https://github.com/Vermeulenfrederik-web/free-space/releases/latest)** en download:

- **Mac:** `FreeSpace-mac.dmg`. Open het en sleep Free Space naar Apps.
  De eerste keer zegt macOS dat de app niet geopend kan worden, omdat ze niet bij Apple geregistreerd is. Ga dan naar Systeeminstellingen, Privacy en beveiliging, en klik onderaan op **Toch openen**. Dat hoeft maar één keer.
- **Windows:** `FreeSpace-windows.zip`. Pak uit en dubbelklik op `FreeSpace.exe`. De catalogus opent in je browser.
  Krijg je een blauwe melding van Windows, klik dan op **Meer informatie** en **Toch uitvoeren**.

## Kies hoe je het gebruikt

| Situatie | Wat je installeert |
|---|---|
| **Alleen een Mac** | De Mac-app. Bij de eerste start staat er meteen een catalogus "Mijn schijven" op je Mac. Geen server nodig. |
| **Home Assistant** (thuis of klein team) | De add-on op Home Assistant, plus de Mac-app op elke Mac. |
| **Server met Docker** (Synology, QNAP, Unraid, Linux) | De container, plus de Mac-app op elke Mac. Collega's zonder Mac gebruiken de webpagina. |
| **Windows** | De losse versie (Python) of een server met Docker. Indexeren gebeurt via de browser (Chrome of Edge). |

### Mac-app zelf bouwen (voor ontwikkelaars)

Gewoon gebruiken? Download de app hierboven. Zelf bouwen kan ook. Nodig: macOS 12 of nieuwer en de Command Line Tools van Apple (`xcode-select --install`).

```bash
git clone https://github.com/Vermeulenfrederik-web/free-space.git
cd free-space/mac
bash build.sh
open "build/Free Space.app"
```

De app staat in de menubalk en in het Dock. Sleep `build/Free Space.app` naar je map Apps als je wil.

### Home Assistant

1. Instellingen, Add-ons, Add-on Store, menu rechtsboven, **Repositories**.
2. Voeg toe: `https://github.com/Vermeulenfrederik-web/free-space`
3. Installeer **Free Space** en start de add-on. Ze verschijnt in de zijbalk.
4. In de Mac-app: Catalogus, Catalogus toevoegen, "Op een server of Home Assistant", adres `http://<home-assistant>:8099`.

Nieuwe versies verschijnen gewoon als update in Home Assistant.

### Server met Docker

```bash
git clone https://github.com/Vermeulenfrederik-web/free-space.git
cd free-space/docker
docker compose up -d
```

Daarna surf je naar `http://<adres-van-de-server>:8099`. Wil je mappen van de server zelf laten indexeren, koppel ze dan in `docker-compose.yml` onder `/media` (voorbeeld staat erin).

### Zonder app, met Python (voor ontwikkelaars)

Installeer [Python 3](https://www.python.org/downloads/) en dubbelklik in de map `standalone` op `start-windows.bat` (Windows) of `start-mac.command` (Mac). De catalogus opent in je browser op `http://localhost:8099`. Collega's in hetzelfde netwerk kunnen meekijken via de naam of het adres van jouw computer.

## Mappen in deze repository

| Map | Inhoud |
|---|---|
| `free_space/` | De catalogus-server en webpagina (Python, geen extra pakketten nodig). Is tegelijk de Home Assistant-add-on. |
| `mac/` | De Mac-app (Swift). |
| `docker/` | Container voor een server zonder Home Assistant. |
| `standalone/` | Startscripts voor Windows en Mac zonder app. |
| `windows/` | Het opstartprogramma voor FreeSpace.exe. |
| `.github/workflows/` | Bouwt bij elke nieuwe Release automatisch de Mac- en Windows-download. |

## Licentie

Free Space is vrije software onder de **GNU General Public License v3.0** (zie `LICENSE`). Je mag het gratis gebruiken, aanpassen en verder verspreiden. Wie een aangepaste versie verspreidt, moet die ook onder de GPL-3.0 en met de broncode beschikbaar stellen.

Gemaakt door [Fred Raket](https://fredraket.be).

Het logo is gebaseerd op het icoon `harddisk` uit [Material Design Icons](https://pictogrammers.com/library/mdi/) (Apache-licentie 2.0).

---

<a name="english"></a>
# Free Space (English)

Free Space is a free catalogue of all your drives, SD cards and projects. Search and browse everything you ever shot, even when the drive is on the shelf. Made by a videographer, for videographers and photographers. Use it on your own, or share one catalogue with your whole team.

## Features

- **Find everything.** Every drive, card and folder in one catalogue. Search by name, browse in Finder-style columns.
- **Safe card offload.** Insert a card, choose "New project", and files are copied and verified with a checksum (MD5), including an MHL report. You see per file whether it already exists elsewhere.
- **In-camera ratings.** Filter on the star ratings you gave in camera (as Lightroom reads them) while offloading.
- **Thumbnails**, including RAW photos and ProRes (via the Mac).
- **Find duplicates**, **where does a project fit?**, **nearly full drives**, **retention per project**, favourites and tags.
- **Works offline.** The Mac app keeps a copy and syncs changes when you are back online.

A full user guide (in Dutch) is in **[HANDLEIDING.md](HANDLEIDING.md)**.

## Solo or with your team

- **Solo creator.** Install the Mac app and you are done. Your catalogue lives on your own Mac. No server, account or internet needed.
- **Team.** Connect the app to a **Home Assistant server** or **your own server** (Synology, QNAP, Unraid or Linux with Docker). Everyone works in the same catalogue:
  - what a colleague indexes, you see too;
  - you see who is online;
  - colleagues without a Mac search via the web page, also on Windows or their phone.
- **On the road.** Away from the office, the Mac app keeps working on its own copy and sends your changes as soon as you are connected again.

Start small and add a server later. Nothing needs to be indexed again.

**Joining a team takes half a minute.** The first time you open Free Space, choose "Join a team". The app finds Home Assistant or the server on your network and takes over the team settings: how project folders are named and which folders go inside. A colleague can also invite you with a link (menu Free Space › Invite a colleague).

## Download

Go to **[Releases](https://github.com/Vermeulenfrederik-web/free-space/releases/latest)**:

- **Mac:** `FreeSpace-mac.dmg`. Open it and drag Free Space to Applications. The first time, macOS blocks the app because it is not registered with Apple: go to System Settings, Privacy & Security, and click **Open Anyway** (only once).
- **Windows:** `FreeSpace-windows.zip`. Unzip and double-click `FreeSpace.exe`; the catalogue opens in your browser. If Windows SmartScreen warns you, click **More info** and **Run anyway**.

## Choose your setup

| Situation | What to install |
|---|---|
| **Just a Mac** | The Mac app. On first launch it creates a catalogue "Mijn schijven" on your Mac. No server needed. |
| **Home Assistant** | The add-on, plus the Mac app on every Mac. |
| **Server with Docker** (Synology, QNAP, Unraid, Linux) | The container, plus the Mac app on every Mac. Others use the web page. |
| **Windows** | The standalone version (Python) or a Docker server. Indexing happens in the browser (Chrome or Edge). |

Build the Mac app: `cd mac && bash build.sh` (needs macOS 12+ and `xcode-select --install`).
Home Assistant: add `https://github.com/Vermeulenfrederik-web/free-space` as an add-on repository.
Docker: `cd docker && docker compose up -d`, then open `http://<server>:8099`.
Windows: install Python 3 and double-click `standalone/start-windows.bat`.

The interface is in Dutch for now. Translations are welcome.

## License

Free Space is free software under the **GNU General Public License v3.0** (see `LICENSE`). You may use, modify and share it for free. If you distribute a modified version, it must also be under GPL-3.0 with its source code available.

Made by [Fred Raket](https://fredraket.be).

The logo is based on the `harddisk` icon from [Material Design Icons](https://pictogrammers.com/library/mdi/) (Apache License 2.0).
