# Mobile Port Game - Test MVP

Deze `Test/`-worktree draait op branch `test/main` en is niet gekoppeld aan Live.

## MVP

- Opens direct in een havensandbox.
- Lokale in-process room service; vrije kamer wordt automatisch gebruikt, anders wordt een nieuwe kamer gemaakt.
- Maximum twee spelers per kamer.
- Barge, shortsea en deepsea zijn bronlabels; trein en vrachtwagen zijn destinations.
- Gedeelde containerstaat, kraanpositie, havenscore, contracten en maximaal twee tijdelijke hulpverzoeken.
- Geen accountservice, backend, SDK of betaalde rewardintegratie.

## Vereisten

- macOS met volledige Xcode 16 of nieuwer.
- iOS 18 SDK of nieuwer.
- Een iPhone 18 Pro-simulator en/of iPad-simulator.

## Openen en bouwen

```bash
cd /Users/adanevanarkel/Desktop/Quint/GitHub/Mobile-Port-Game/Test
open MobilePortGame.xcodeproj
```

In Xcode:

1. Kies scheme `MobilePortGame`.
2. Kies onder Destination een iPhone 18 Pro of iPad.
3. Voer **Product > Run** uit (`Cmd-R`).

CLI simulatorbuild:

```bash
xcodebuild \
  -project MobilePortGame.xcodeproj \
  -scheme MobilePortGame \
  -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' \
  build
```

Voor een specifiek iPhone 18 Pro destination:

```bash
xcodebuild \
  -project MobilePortGame.xcodeproj \
  -scheme MobilePortGame \
  -sdk iphonesimulator \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  build
```

## Unit tests

Via Xcode: **Product > Test** (`Cmd-U`) op het `MobilePortGame`-scheme.

Core package:

```bash
cd /Users/adanevanarkel/Desktop/Quint/GitHub/Mobile-Port-Game/Test
swift test
```

Geteste onderwerpen: containers en lift/drops, room-capaciteit, matchmaking, hulpverzoeken, havenscore en shared contractvoortgang.

## Handmatige test

1. De app opent automatisch een lokale kamer. Kies **Neem kraan in gebruik**.
2. De voorgestelde opdracht en pijl wijzen de container aan. Je mag een andere container en bestemming kiezen. De pijl is geel zolang je nog moet sturen en groen als de spreader horizontaal boven het doel staat.
3. Houd de thumbstick vast: links/rechts verplaatst de kraan, voor/achter de spreader. De uitslag bepaalt de snelheid; loslaten stopt de beweging. Houd **Omlaag** vast tot de status aangeeft dat de hoogte juist is en kies **Vergrendel container**. Houd **Omhoog** vast tot de spreader niet verder gaat; alleen de container beweegt, niet het schip.
4. Na het vergrendelen wijst dezelfde pijl naar de bestemming. Stuur tot de pijl groen is, laat de spreader zakken tot de status aangeeft dat de loshoogte juist is en kies **Ontgrendel container**.
5. Herhaal met een volgende container. Met **Vraag hulp** kun je maximaal twee tijdelijke hulpverzoeken plaatsen.

Groen bevestigt alleen de horizontale positie; vergrendelen en lossen vereisen ook de juiste hoogte. De route is een voorstel, geen verplichte bestemming. Horizontale beweging kan alleen op hoogte 3. Met een container kan zakken alleen boven een bestemming; maximaal drie containers kunnen daar worden gestapeld. De containerkleuren verwijzen naar het bronschip.

De kraan toont groen **CONTAINER BEVESTIGD** wanneer een container vastzit en rood **GEEN CONTAINER** wanneer de grijper leeg is. De empty handler en reachstacker zijn nog niet geïmplementeerd; daar zijn de lampen dus nog niet zichtbaar.

## MVP-beperkingen

- Multiplayer is alleen in-process en niet over meerdere apparaten/processen.
- Er is nog geen persistentie, echte WebSocket-server, account of cloudroom.
- Er is geen rewarded-ad SDK. De stub blijft optioneel en uitgeschakeld.
