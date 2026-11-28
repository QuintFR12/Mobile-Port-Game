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
2. Het actieve bovenaanzicht staat altijd compact bij de haven; **Alle lagen** opent het volledige overzicht van het binnenvaartschip. Elke laag heeft in dit voorbeeld 4 posities breed en 15 TEU-posities lang; laag 1 is de bodem en laag 6 de bovenste laag. Dit is theoretisch 360 TEU, niet een algemene maat voor alle schepen. Blauw moet worden gelost, grijs blijft aan boord en oranje is geblokkeerd door resterende lading erboven. Een 40ft-container beslaat twee opeenvolgende vakken. Neem de kraan in gebruik en kies een bereikbare opdracht op de actieve laag en de treinwagon, vrachtwagen of backreach als losplek.
3. Houd de thumbstick vast: links/rechts verplaatst de kraan, voor/achter de spreader. De uitslag bepaalt de snelheid; loslaten stopt de beweging. **Omhoog** en **Omlaag** kunnen tegelijkertijd met de stick worden vastgehouden. Laat de spreader zakken en kies **Vergrendel container**. Alleen de container beweegt, niet het schip.
4. Na het vergrendelen wijst dezelfde pijl naar de gekozen bestemming. Stuur tot de pijl groen is, laat de spreader zakken tot de loshoogte en kies **Ontgrendel container**. De voortgang staat compact bovenin.
5. De hoogste laag met open losopdrachten is actief. Nadat alle geplande opdrachten op die laag zijn gelost, wordt automatisch de volgende lagere laag actief. Lading buiten het losplan blijft aan boord; als die een opdracht blokkeert, meldt het plan dit en wordt niets automatisch verplaatst. Na alle drie geplande containers meldt het spel dat het losplan klaar is. Met **Vraag hulp** kun je maximaal twee tijdelijke hulpverzoeken plaatsen.

Op iPad heeft de haven een eigen vlak tussen de score-/opdrachtbalk en de bediening. Kies een container of bestemming via de keuzemenu's bovenin. De thumbstick staat linksonder en de hoogteknoppen rechtsonder; de camerastand past zich aan het beschikbare vlak aan. Op iPhone blijft de bediening onder de haven staan. Verticaal scrollen is alleen actief wanneer de inhoud niet op het scherm past.

Groen bevestigt de horizontale positie en het passende spreaderformaat; vergrendelen en lossen vereisen ook de juiste hoogte. De route is een voorstel, geen verplichte bestemming. Maximaal drie containers kunnen per bestemming worden gestapeld. De containerkleuren verwijzen naar het bronschip.

De startwereld heeft drie geplande binnenvaartcontainers, waarvan één onder een andere staat, en één container die aan boord blijft. Het rooster is een schematisch voorbeeld; de beperkte 3D-haven is geen schaalmodel van alle 360 posities en toont alleen de voorbeeldlading. Het rooster toont zes lagen, maar de kraanhoogte in de huidige sandbox is beperkt; de voorbeeldlading staat op laag 1 en 2. Voor shortsea en deepsea is nog geen Bay/Row/Tier-plan geïmplementeerd. Met **Spreader: 20ft → 40ft** rechts bij de bediening schuift de spreader zichtbaar geleidelijk naar 40ft; de omgekeerde knop trekt hem in. Tijdens die beweging kan de kraan niet bewegen of vergrendelen. Verstellen kan alleen zonder vastgehouden container, met een werkende kraan en voldoende vrije ruimte. De spreader moet bij vergrendelen exact overeenkomen met de containermaat. Bij stapelen mag een 20ft-container op een 40ft-container, maar geen 40ft-container op een 20ft-container. De machinist kiest zelf de volgorde en losplek.

Met **Schuin**, **Boven** of **Spreader** boven de haven wissel je tussen het schuine overzicht, bovenaanzicht en een volledig close-upbeeld van de spreader. Daarnaast toont een klein beeld de andere camerahoek naast de hoofdweergave; in de close-up blijft het havenoverzicht met doelpijl zichtbaar. De spreadercamera toont de grijperhoeken en ruimte eronder. De camerakeuze verandert de kraanbesturing niet.

De spreader en een vastgehouden container botsen met andere containers en de zichtbare vrachtwagencabine. De beweging stopt bij contact; herhaald aandrukken tegen hetzelfde obstakel telt niet telkens opnieuw als schade. Bij drie botsingen is de kraan geblokkeerd totdat de eigenaar **Repareer kraan (gratis)** kiest. Laat daarna de bediening los voordat je verdergaat. Scheepsblokken, kraanconstructie en andere decoratie zijn nog geen botsingsobjecten. Meldingen verschijnen tijdelijk boven de haven zonder de bediening te verschuiven.

De kraan toont groen **CONTAINER BEVESTIGD** wanneer een container vastzit en rood **GEEN CONTAINER** wanneer de grijper leeg is. De empty handler en reachstacker zijn nog niet geïmplementeerd; daar zijn de lampen dus nog niet zichtbaar.

## MVP-beperkingen

- Multiplayer is alleen in-process en niet over meerdere apparaten/processen.
- Er is nog geen persistentie, echte WebSocket-server, account of cloudroom.
- Er is geen rewarded-ad SDK. De stub blijft optioneel en uitgeschakeld.
