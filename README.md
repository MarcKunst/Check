# Check

Een boodschappenlijstje voor Android dat je samen bijhoudt.

- Een lijstje per winkel, op alle telefoons gelijk
- Zelf de volgorde kiezen door een product ingedrukt te houden en te slepen
- Afgevinkte producten blijven staan en komen bij het typen als suggestie terug
- Elk product krijgt vanzelf een emoji, en je kunt zelf een andere kiezen
- Plak of deel de link van een recept en kies welke ingrediënten je nodig hebt
- Werkt door zonder bereik en werkt de lijst later bij

## Firebase instellen

De lijstjes staan in Firestore. Een gratis project is genoeg.

1. Maak een project op [console.firebase.google.com](https://console.firebase.google.com).
2. Maak een Firestore-database in productiemodus en zet bij Authentication **Anoniem** aan.
3. Plak [rules/firestore.rules](rules/firestore.rules) bij Firestore onder **Regels** en publiceer ze.
4. Voeg een Android-app toe met pakketnaam `nl.marckunst.check` en zet de waarden uit `google-services.json` in [lib/config.dart](lib/config.dart). Die waarden zijn niet geheim.

Een huishouden heeft een willekeurige code van 12 tekens. Alleen wie de code kent, kan meedoen. De regels worden bij elke wijziging getest met `rules/rules.test.mjs`.

## Bijwerken

Alles wat op `main` komt wordt gebouwd, getest en uitgebracht als [release](https://github.com/MarcKunst/Check/releases). De app ziet dat bij het openen en toont een knop om bij te werken.

Daarvoor zijn eenmalig twee secrets nodig, bij **Settings, Secrets and variables, Actions**:

- `CHECK_KEYSTORE`: de keystore als base64, met daarin een sleutel met de naam `check`
- `CHECK_PASSWORD`: het wachtwoord van de keystore en de sleutel

## Bouwen en testen

```
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

Bij elke pull request klikt `tool/e2e.py` de app door op een Android-emulator, met een tweede telefoon ernaast om het delen te testen. Die test gebruikt de emulators van Firebase, niet de echte lijstjes.

## Licentie

MIT, zie [LICENSE](LICENSE). De lettertypes hebben een eigen licentie, zie `assets/fonts/`. De emojilijst komt uit [emojibase](https://emojibase.dev) (MIT).
