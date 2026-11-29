# Mobile Port Game - Test MVP

Deze `Test/`-worktree draait op branch `test/main` en is niet gekoppeld aan Live.

## MVP

- Opens direct in een havensandbox.
- Lokale in-process room service; vrije kamer wordt automatisch gebruikt, anders wordt een nieuwe kamer gemaakt.
- Maximum twee spelers per kamer.
- Barge, shortsea en deepsea zijn bronlabels; trein en vrachtwagen zijn destinations.
- Gedeelde containerstaat, kraanpositie, havenscore, contracten en maximaal twee tijdelijke hulpverzoeken.
- Eén optionele vrachtwagenmissie; vrachtwagens rijden na laden of lossen weg.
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

Geteste onderwerpen: directe containeropname, truck laden/lossen en vertrek, missievoortgang, kadeplaatsing, room-capaciteit, matchmaking, hulpverzoeken en havenscore.

## Handmatige test

1. De app opent automatisch een lokale kamer. Kies **Neem kraan in gebruik**. Je hoeft geen container vooraf te selecteren.
2. Gebruik de thumbstick zelf: links/rechts beweegt de kraan en voor/achter beweegt de trolley met de spreader. De uitslag bepaalt de snelheid; loslaten stopt. Gebruik **Omhoog** en **Omlaag** om de spreader te hijsen of te laten zakken. Er is geen knop die de kraan automatisch naar de container verplaatst.
3. Breng de spreader boven een bereikbare container, stel zo nodig de maat in op exact 20ft of 40ft, laat hem zakken tot de bovenkant en kies **Vergrendel container**. Dat werkt ook voor eerder neergezette containers. Bovenliggende lading en botsingen kunnen het oppakken verhinderen. De groene lamp **CONTAINER BEVESTIGD** verschijnt alleen wanneer de container echt vastzit; anders is **GEEN CONTAINER** rood.
4. Verplaats de vastgehouden container naar de treinwagon, vrachtwagen, backreach of een vrije bereikbare kadeplek. De optionele missie markeert één shortsea-container geel; alleen die missiecontainer op de vrachtwagen telt als missievoortgang. Andere containers blijven vrij te verplaatsen. Na laden rijdt de vrachtwagen met de lading weg; een aankomende vrachtwagen met lading rijdt weg zodra de kraan de laatste container heeft verwijderd. Kadeplaatsing wordt geweigerd boven water, op een bezette/overlappende plek of bij ongeldige ondersteuning; een 20ft-container mag op 40ft staan, maar niet andersom. De kraanstapel is maximaal drie hoog.
5. Kies **Schuin**, **Boven** of **Spreader** voor de hoofdweergave. In spreaderstand zie je de haven in een klein beeld met doelpijl; de spreadercamera toont de zone onder de grijper vanuit het machinistencabinegebied. **Vraag hulp** plaatst maximaal twee tijdelijke hulpverzoeken.

Op iPad heeft de haven een eigen vlak tussen de score-/opdrachtbalk en de bediening. Een bestemming kiezen bovenin is optioneel nadat de container vastzit. De thumbstick staat linksonder en de hoogteknoppen rechtsonder; de camerastand past zich aan het beschikbare vlak aan. Op iPhone blijft de bediening onder de haven staan. Verticaal scrollen is alleen actief wanneer de inhoud niet op het scherm past.

Na vergrendelen toont de pijl de actuele losplek; groen bevestigt dat die horizontaal geldig is en de spreadermaat klopt. Vergrendelen en lossen vereisen ook de juiste hoogte. Met **Spreader: 20ft → 40ft** schuift de spreader zichtbaar geleidelijk uit; de omgekeerde knop trekt hem in. Tijdens het verstellen kan de kraan niet bewegen of vergrendelen. De containerkleuren verwijzen naar het bronschip.

De spreader en een vastgehouden container botsen met andere containers en de zichtbare vrachtwagencabine. De beweging stopt bij contact; herhaald aandrukken tegen hetzelfde obstakel telt niet telkens opnieuw als schade. Bij drie botsingen is de kraan geblokkeerd totdat de eigenaar **Repareer kraan (gratis)** kiest. Laat daarna de bediening los voordat je verdergaat. Scheepsblokken, kraanconstructie en andere decoratie zijn nog geen botsingsobjecten. Meldingen verschijnen tijdelijk boven de haven zonder de bediening te verschuiven.

De kraan toont groen **CONTAINER BEVESTIGD** wanneer een container vastzit en rood **GEEN CONTAINER** wanneer de grijper leeg is. De empty handler en reachstacker zijn nog niet geïmplementeerd; daar zijn de lampen dus nog niet zichtbaar.

## MVP-beperkingen

- Multiplayer is alleen in-process en niet over meerdere apparaten/processen.
- Er is nog geen persistentie, echte WebSocket-server, account of cloudroom.
- Er is geen rewarded-ad SDK. De stub blijft optioneel en uitgeschakeld.
