# Anchorit im App Store veröffentlichen

## TestFlight 1.1 vorbereiten

Das App-Target `Anchor` ist in Debug und Release auf **Version 1.1, Build 26** eingestellt.
Diese Werte gelten für iOS und macOS. Ausgangspunkt ist der bereits installierte Build 25;
falls inzwischen ein höherer Build verwendet wurde, muss auch die nächste Nummer höher sein.

1. Für den neuen Stand ausdrücklich den Branch **`feature/ui-modernisierung-ios-macos`**
   auswählen — sowohl beim lokalen Checkout als auch beim späteren manuellen Xcode-Cloud-Lauf.
2. In **App Store Connect → Anchorit → Xcode Cloud → Einstellungen → Buildnummer → Nächste
   Buildnummer → Bearbeiten** den Cloud-Zähler auf **mindestens 26** setzen. Xcode Cloud führt einen eigenen
   Zähler; die Änderung von `CURRENT_PROJECT_VERSION` im Projekt allein korrigiert ihn nicht.
   Für macOS muss die Buildnummer auch über Versionswechsel hinweg steigen.
   [Apple: Nächste Buildnummer für Xcode Cloud festlegen](https://developer.apple.com/documentation/xcode/setting-the-next-build-number-for-xcode-cloud-builds)
3. Nach Übernahme der Änderungen ein **neues Archiv bzw. einen neuen Cloud-Lauf** mit dem
   vorgesehenen Commit erstellen. Ein bereits erzeugtes Archiv behält seine alte Version und
   Buildnummer. Die erzeugten iOS- und macOS-Bundles müssen `CFBundleShortVersionString = 1.1`
   und `CFBundleVersion = 26` beziehungsweise die inzwischen höhere gewählte Nummer enthalten.

Für einen späteren lokalen Archivlauf erzeugt der bestehende Befehl beide Plattformarchive und
prüft ihre Versionswerte:

```bash
bash Scripts/release.sh archive 1.1 26
```

Die Versionsvorbereitung legt keinen `release-*`-Tag an und startet keinen Upload. Der unten
beschriebene Release-Workflow verteilt Builds automatisch; ein Tag oder Cloud-Lauf mit
Verteilung ist deshalb ein eigener, ausdrücklich auszulösender Schritt.

## Lokale Prüfung und Archiv — historisches Beispiel 1.0

Die folgenden `1.0`-/`24`-Befehle dokumentieren den früheren Ablauf. Für TestFlight 1.1 gelten
die Version, Buildnummer und Branch-Auswahl im Abschnitt oben.

```bash
bash Scripts/release.sh verify
bash Scripts/release.sh preflight
ruby Scripts/app-store.rb status 1.0
bash Scripts/release.sh archive 1.0 24
```

`verify` führt die macOS-Unit-Tests aus und kompiliert beide Release-Bundles. `preflight` prüft die
Texte in [Metadaten.md](Metadaten.md), die Kontaktdaten, die Bildformate und die öffentlichen
Support- und Datenschutzseiten. Die Archive liegen unter `build/release/1.0-24`. Ein erneuter
Archivlauf prüft vorhandene Archive derselben Versions- und Buildnummer. Für geänderten
Quellstand eine neue Buildnummer verwenden. Die Skripte schreiben ihre Protokolle unter
`build/release`. Mit `ANCHORIT_RELEASE_OUTPUT` kann ein anderer Ausgabeordner gewählt werden.

Am 28. November 2026 waren die Versionen 1.0 für iOS und macOS in App Store Connect in Vorbereitung.
Die TestFlight-Liste zeigte einen Uploadversuch für Build 23. Der höchste bereitstehende Build
war 19 auf iOS und 22 auf macOS. Vor dem nächsten Upload den Stand erneut lesen. Auf dem Mac muss
die Buildnummer auch über App-Versionen hinweg steigen.

## Bilder für beide Sprachen erzeugen

```bash
bash Scripts/store-screenshots.sh ios
bash Scripts/store-screenshots.sh mac
```

Die Bilder erscheinen unter `build/release/Screenshots/de` und `en`. Beide Läufe starten mit
Demodaten. iOS braucht die Laufzeit iOS 26.5. Eine andere installierte Laufzeit lässt sich über
`ANCHORIT_SIMULATOR_RUNTIME` wählen. Der Mac-Lauf zeichnet das gerenderte App-Fenster mit
1440 × 900 Punkten im Debug-Modus auf. Nach Sichtprüfung die gewünschten Sprachordner nach
[Screenshots/](Screenshots/) übernehmen.
Deutsch fällt für bestehende Aufnahmen auf die Dateien im übergeordneten Ordner zurück.

## Einmaliger Zugang und Xcode Cloud

Für die API `ASC_KEY_ID` und `ASC_KEY_PATH` in der lokalen Shell setzen. Der Pfad zeigt auf die
privat gespeicherte `.p8`-Datei. Für einen Teamschlüssel zusätzlich `ASC_ISSUER_ID` setzen.
Ein individueller Schlüssel für einen Benutzer mit Zugriff auf Anchorit reicht für die
Store-Schritte, soweit dessen Rolle sie erlaubt. Für Xcodes automatisches Provisioning ist
ein Teamschlüssel oder ein angemeldeter Xcode-Account erforderlich.
[Apple zu API-Schlüsseln](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api)

Der Workflow **Anchorit Release** ist beim bestehenden Xcode-Cloud-Produkteintrag **Fyndara**
eingerichtet. Er startet für Git-Tags `release-*`, führt macOS-Tests aus und archiviert iOS und
macOS mit der Bereitstellungsoption **App Store Connect**. Beide Archive gehen an die bestehende
interne TestFlight-Gruppe **Fyndara**. Vor dem ersten Lauf den nächsten Cloud-Build über alle
bereits verwendeten macOS-Buildnummern setzen. Xcode Cloud führt
[`ci_post_clone.sh`](../ci_scripts/ci_post_clone.sh) nach dem Checkout aus und prüft dabei
Designregeln, Übersetzungen und Property-Listen.
[Apple zu Release-Workflows](https://developer.apple.com/documentation/xcode/creating-a-workflow-that-builds-your-app-for-distribution) ·
[Apple zur Buildnummer](https://developer.apple.com/documentation/xcode/setting-the-next-build-number-for-xcode-cloud-builds)

## TestFlight und App Review — historisches Beispiel 1.0

Auch die folgenden Upload- und Review-Befehle zeigen den früheren Stand `1.0 (24)`; sie sind
keine Anweisung, diese Version erneut zu verteilen.

Vor Freigabe eines TestFlight-Builds [CloudKit Production prüfen](../CloudKit_Schema_Anleitung.md).
Für einen Upload außerhalb von Xcode Cloud das geprüfte Archiv verwenden.

```bash
bash Scripts/release.sh upload 1.0 24
```

Nach Apples Verarbeitung den exakten Build auf den Geräten testen. Siri auf dem iPhone und einen
iCloud-Abgleich in beide Richtungen mit demselben TestFlight-Stand abnehmen. Danach je Plattform
den Build zuweisen und Store-Texte, Review-Notizen und Bilder in den Entwurf übernehmen.

```bash
ruby Scripts/app-store.rb draft iOS 1.0 24
ruby Scripts/app-store.rb draft macOS 1.0 24
ruby Scripts/app-store.rb media iOS 1.0
ruby Scripts/app-store.rb media macOS 1.0
```

Der Bild-Upload nutzt Apples Asset Library und vorhandene freie Platzierungen. Bei späteren
Updates können die Neuerungen in `AppStore/Updates/<Version>.<Sprache>.txt` vorbereitet werden,
mit `de-DE` und `en-US` als Sprachkennungen. Preis, Länder, Altersfreigabe, Datenschutzangaben,
Händlerstatus und Review-Kontakt im Apple-Konto anhand der Angaben des Anbieters prüfen.

Nach Freigabe durch den Verantwortlichen senden die `submit`-Aufrufe die gewählte Version und
Buildnummer an App Review. `publish` veröffentlicht die von Apple genehmigte Version auf der
gewählten Plattform.

```bash
ruby Scripts/app-store.rb submit iOS 1.0 24
ruby Scripts/app-store.rb submit macOS 1.0 24
ruby Scripts/app-store.rb status 1.0
ruby Scripts/app-store.rb publish iOS 1.0
ruby Scripts/app-store.rb publish macOS 1.0
```
