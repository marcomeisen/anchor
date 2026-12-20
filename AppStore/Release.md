> **Für 1.2 gilt [Einreichung-1.2.md](Einreichung-1.2.md)** (Build 29, Schritte in App Store Connect).
> Dieses Dokument beschreibt den allgemeinen Ablauf am Beispiel von 1.1.

# Anchorit 1.1 für App Store Connect vorbereiten

Stand: **7. Dezember 2026**. Branch: **`feature/ui-modernisierung-ios-macos`**.
Das App-Target verwendet für iOS und macOS **Version 1.1, Build 26**. Build 26 ist ein
Vorbereitungswert, keine reservierte Nummer. Vor dem Archivieren im Konto prüfen, ob inzwischen
26 oder eine höhere Nummer verwendet wurde. Für macOS muss die Nummer auch gegenüber älteren
App-Versionen steigen.

## Fertig vorbereitet

- [Metadaten.md](Metadaten.md): Beschreibung, Werbetext, Keywords und Review-Notizen auf Deutsch und Englisch.
- [Updates/1.1.de-DE.txt](Updates/1.1.de-DE.txt) und [Updates/1.1.en-US.txt](Updates/1.1.en-US.txt): Neuerungen für beide Plattformen.
- [TestFlight-1.1.md](TestFlight-1.1.md): Testhinweise für den konkreten neuen Build.
- [Screenshots-1.1.md](Screenshots-1.1.md): 44 Aufnahmen, Reihenfolge und Sichtprüfung.
- [Codex-Release-1.1.md](Codex-Release-1.1.md): Auftrag für Codex auf dem Mac mit Xcode.

**Noch nicht erfolgt:** neue native Aufnahmen, native Builds und Gerätetests dieses Standes,
signierte Archive, Upload und Übernahme in App Store Connect. Die vorhandenen JPEGs unter
`AppStore/Screenshots` stammen aus Version 1.0; sie werden für 1.1 nicht automatisch verwendet.

## 1. Auf dem Mac den richtigen Stand öffnen

Im Terminal des lokalen Anchorit-Projekts:

```bash
git status --short --branch
git switch feature/ui-modernisierung-ios-macos
git pull --ff-only
```

Lokale Änderungen zuerst erhalten; keinen erzwungenen Checkout oder Reset verwenden. In Xcode
`Anchor.xcodeproj` öffnen und das gemeinsame Scheme **Anchor** wählen. Das Produkt heißt
**Anchorit.app**.

Voraussetzungen sind ein Mac, vollständiges aktives Xcode und eine iOS-Simulatorlaufzeit ab
dem Deployment-Target des Projekts (derzeit 26.5). Das Aufnahmeskript nennt fehlende Komponenten.
Für die Aufnahmen wird kein App-Store-Connect-Schlüssel benötigt.

## 2. Store-Unterlagen mit einem Befehl erzeugen

```bash
bash Scripts/release.sh prepare-store 1.1
```

Der Befehl prüft die Store-Texte, führt die macOS-Unit-Tests aus, kompiliert die Release-App für
iOS und macOS und erstellt **44 echte Aufnahmen mit Demodaten**. Er prüft Bildgrößen,
Alphakanäle, Vollständigkeit und Übereinstimmung mit dem aktuellen Quellstand.

Ergebnis: **`build/release/Store-1.1/`**.

| Ordner oder Datei | Inhalt |
|---|---|
| `Metadata/de-DE/`, `Metadata/en-US/` | Je ein kopierfertiges Textfeld für beide Sprachen |
| `Metadata/review-notes.txt` | Gemeinsame deutsch-englische Review-Notizen |
| `Metadata/metadata.json` | Alle Versionsfelder zusammen; Veröffentlichung auf `MANUAL` vorbereitet |
| `Screenshots/de/`, `Screenshots/en/` | Neue App-Screenshots |
| `Screenshots/manifest-ios.json`, `manifest-macos.json` | Quellstand, Version, Build und SHA-256 je Aufnahme |
| Begleitdokumente | Texte, TestFlight-Testhinweise und Anleitung zur Sichtprüfung |

Die technischen Aufnahmen liegen zusätzlich unter `build/release/Screenshots`. Diese Quelle
verwendet das Uploadskript standardmäßig. Für einen anderen Ausgabeordner
`ANCHORIT_RELEASE_OUTPUT` setzen. Die Bilder vor der Übernahme visuell prüfen; Dateiprüfungen
bestätigen weder eine fehlerfreie Oberfläche noch den Geräteabgleich.

Einzelschritte:

```bash
ruby Scripts/app-store.rb metadata 1.1
bash Scripts/store-screenshots.sh all
ruby Scripts/app-store.rb preflight 1.1
ruby Scripts/app-store.rb package 1.1
```

`metadata` prüft und exportiert nur die Texte und benötigt weder Xcode noch einen Apple-Zugang.
`all` nimmt beide iPhone-Größen, iPad und Mac auf. `ios` und `mac` sind getrennte vollständige
Plattformläufe. `iphone`, `iphone-large` und `ipad` dienen als einzelne Vorschau; sie ersetzen
keinen vollständigen Plattformnachweis. Ein alter oder nachträglich veränderter Bildsatz wird
beim Vorabcheck und vor einem Medien-Upload abgewiesen.

## 3. Native Abnahme des vorgesehenen Builds

Auf iPhone, iPad und Mac Navigation, Wochenansichten, Texteingabe und Bearbeitung prüfen.
Besonders für diese Version:

- „Nach Tag“ auf dem iPhone zeigt Ankernamen auch ohne zugewiesene Aufgaben.
- Das Mac-Raster bleibt im schmalen Fenster lesbar; Kopfzeile und Zeilen scrollen zusammen.
- `Bericht #2 fr` beziehungsweise `Write report #2 fr` setzt Anker und Freitag wie angezeigt.
- Eine reine Titeländerung entfernt die vorhandene Ankerzuordnung nicht.
- Die iCloud-Diagnose ist auf dem iPhone erreichbar und meldet eine bloße Kontoanmeldung nicht als bestätigten vollständigen Abgleich.
- Mit demselben TestFlight-Stand und demselben iCloud-Konto einen neuen Testanker mit Aufgabe auf dem Mac anlegen, auf dem iPhone prüfen und eine Änderung in Gegenrichtung prüfen.

Den letzten Punkt an den tatsächlich auf beiden Geräten vorhandenen Daten prüfen. Eine
„Aktuell“-Anzeige allein ersetzt diese Prüfung nicht. Private JSON-Exporte und persönliche
Aufgaben aus Fehlerberichten werden nicht als Store-Demodaten verwendet.

## 4. Neue Archive erstellen und übertragen

Mit lokal eingerichtetem API-Zugang zunächst den aktuellen Stand lesen:

```bash
ruby Scripts/app-store.rb status
```

`status` ohne Versionsfilter ist für die plattformübergreifende Buildnummernprüfung wichtig.
Die folgenden Beispiele setzen voraus, dass **26 noch unbenutzt** ist:

```bash
bash Scripts/release.sh archive 1.1 26
```

Das erzeugt `build/release/1.1-26/iOS.xcarchive` und `macOS.xcarchive` und prüft Signatur,
Bundle-ID, Version, Build und CloudKit-Production-Berechtigungen. Ein Quellenfingerabdruck
je Plattform verhindert die Wiederverwendung eines Archivs aus abweichendem App-Code.
Der gültige Herkunftsnachweis entsteht erst nach erfolgreicher Archivprüfung. Für eine alte
Archivmappe ohne Nachweis einen neuen Build mit unbenutzter Nummer erzeugen. Bei verändertem
App-Code neue Screenshots und neue Archive erstellen.

Ein Upload ist ein eigener Schritt:

```bash
bash Scripts/release.sh upload 1.1 26
```

Danach Apples Verarbeitung abwarten. Der Build muss für die jeweilige Plattform verfügbar und
gültig sein. Ein ausschließlich für interne TestFlight-Tests erstellter Build kann nicht für
die öffentliche Store-Version gewählt werden. Den vorgesehenen TestFlight-Build auf den
Geräten abnehmen; die Testhinweise stehen in `TestFlight-1.1.md`.

## 5. Beide Versionsentwürfe vorbereiten

### Direkt in App Store Connect

In der bestehenden App **Anchorit** je Plattform **iOS** und **macOS** die Version **1.1**
anlegen oder den vorhandenen bearbeitbaren Entwurf öffnen. Den geprüften Build wählen.
Beschreibung, Werbetexte, Keywords und Neuerungen für Deutsch und Englisch aus `Metadata`
übernehmen. Die gemeinsamen Review-Notizen aus `review-notes.txt` einfügen. Name und Untertitel
stehen in `Metadaten.md`; die bestehenden Werte vor Änderungen vergleichen.

Im Medienmanager je Sprache die neuen Screenshots der passenden Displaygröße zuordnen und
die geerbten alten Platzierungen ersetzen. Die Reihenfolge steht in `Screenshots-1.1.md`.
Den vorhandenen Review-Kontakt prüfen und **manuelle Veröffentlichung** auswählen.

### Mit dem vorbereiteten API-Skript

Mit lokal eingerichtetem Zugang und einem verarbeiteten Build 26:

```bash
ruby Scripts/app-store.rb draft iOS 1.1 26
ruby Scripts/app-store.rb draft macOS 1.1 26
ruby Scripts/app-store.rb media iOS 1.1 --replace
ruby Scripts/app-store.rb media macOS 1.1 --replace
ruby Scripts/app-store.rb status 1.1
```

`draft` setzt Beschreibung, Werbetext, Keywords, Neuerungen, Support-URL, Copyright,
Review-Notizen, Build und manuelle Veröffentlichung. Es ändert Name und Untertitel nicht und
erfindet keinen fehlenden Review-Kontakt. Alle Texte werden vor den Schreibzugriffen geprüft.

`media --replace` verarbeitet zuerst den neuen Bildsatz und ersetzt dann ausschließlich
Screenshot-Platzierungen im gewählten **bearbeitbaren Versionsentwurf**, in den vorbereiteten
Sprachen und Displaygruppen. Es setzt die Reihenfolge ausdrücklich. Bilder in Apples Asset
Library und Platzierungen der veröffentlichten Version werden dabei nicht gelöscht. Ein
unterbrochener Lauf kann mit demselben Befehl fortgesetzt werden. Ohne `--replace` bricht das
Skript ab, wenn sonst alte und neue Bilder vermischt würden.

Um das fertige Paket als Quelle zu verwenden, vor den `media`-Befehlen setzen:

```bash
export ANCHORIT_SCREENSHOTS_PATH="$PWD/build/release/Store-1.1/Screenshots"
```

Für die API sind `ASC_KEY_ID` und `ASC_KEY_PATH` erforderlich; bei einem Teamschlüssel zusätzlich
`ASC_ISSUER_ID`. Der Pfad verweist auf eine lokal gespeicherte `.p8`-Datei. Schlüssel weder in den
Chat noch in Git übernehmen. Xcodes Provisioning benötigt einen angemeldeten Xcode-Account
oder einen geeigneten Teamschlüssel.

## 6. Review und Veröffentlichung

Nach Geräteabnahme und Sichtprüfung im Konto fehlen noch die abschließende Kontrolle des
Review-Kontakts, der Datenschutzangaben, der bestehenden Verfügbarkeit und der Build-Zuordnung.
`draft`, `media` und `prepare-store` senden keine Version an App Review.

Einreichen und spätere Veröffentlichung sind getrennte Schritte nach Freigabe des konkreten
Entwurfs. Im Konto zunächst „Zur Prüfung hinzufügen“, dann „Zur Prüfung einreichen“. Mit
manueller Veröffentlichung bleibt eine genehmigte Version bis zur Freigabe des Entwicklers
zurückgehalten. Für iOS und macOS den jeweiligen Status prüfen.

## Alternative: Xcode Cloud

Xcode Cloud führt einen **eigenen Buildzähler**. Vor einem Lauf den nächsten Build über alle
bisher verwendeten macOS-Buildnummern setzen und ausdrücklich den Feature-Branch bzw. den
geprüften Commit wählen. `CURRENT_PROJECT_VERSION` allein ändert den Cloud-Zähler nicht.

Die frühere Dokumentation nennt einen Workflow **Anchorit Release** unter dem Produkteintrag
**Fyndara**, ausgelöst durch `release-*`-Tags und mit automatischer interner TestFlight-Verteilung.
Diese Konfiguration ist hier nicht live geprüft. Keinen solchen Tag allein zum Prüfen erzeugen.
Ein normaler Cloud-Archivlauf erzeugt die neuen Screenshots nicht automatisch.

## Apple-Referenzen

- [Screenshot-Anforderungen](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)
- [Versionsfelder und Textlimits](https://developer.apple.com/help/app-store-connect/reference/app-information/platform-version-information/)
- [Neue Version anlegen](https://developer.apple.com/help/app-store-connect/update-your-app/create-a-new-version/)
- [App zur Prüfung einreichen](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-app/)
- [Manuelle Veröffentlichung](https://developer.apple.com/help/app-store-connect/manage-your-apps-availability/select-an-app-store-version-release-option/)
- [Xcode-Cloud-Buildnummer](https://developer.apple.com/documentation/xcode/setting-the-next-build-number-for-xcode-cloud-builds)
