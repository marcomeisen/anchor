# Anchorit 1.2 einreichen

Stand: **20. Dezember 2026**. Kandidat ist **Build 29** (iOS und macOS, seit 17.12. in
TestFlight), gebaut aus `main` @ `ff2c7f5`. Seitdem hat sich am App-Code (`Anchor/`,
`Anchor.xcodeproj`) nichts geändert; dieser Stand liefert also dieselben Bilder wie Build 29.
Nur die Store-Texte sind nachgezogen: Beschreibung und Neuerungen nennen die freie Reihenfolge
der Erfassung („morgen #2 Arzt anrufen“), die Build 29 mitbringt.

Kein CloudKit-Schritt: seit 1.0 (Build 24) gibt es keine Modelländerung, alle Felder sind in
Production. Die Export-Compliance beantwortet `ITSAppUsesNonExemptEncryption = false`.

Alles, was im Repo vorbereitet werden kann, ist vorbereitet. Offen sind nur die Schritte am Mac
und im Konto, in dieser Reihenfolge.

## 1. Build 29 abnehmen

Auf iPhone, iPad und Mac die Punkte aus [TestFlight-1.2.md](TestFlight-1.2.md) durchgehen
(Widget, Rückblick → Setzen, Erinnerungsfrage, Neuinstallation mit iCloud, Erfassung in freier
Reihenfolge). Findet sich ein Fehler: beheben, neuer Build **≥ 30**
(`bash Scripts/release.sh archive 1.2 30`, dann `upload 1.2 30`), danach weiter mit Schritt 2.

## 2. Store-Paket auf dem Mac erzeugen

```bash
git switch main && git pull --ff-only
caffeinate -dimsu &        # Mac-Aufnahmen brauchen ein waches, entsperrtes Display
bash Scripts/release.sh prepare-store 1.2
```

Ergebnis: `build/release/Store-1.2/` mit `Metadata/de-DE`, `Metadata/en-US`,
`Metadata/review-notes.txt` und 44 Aufnahmen unter `Screenshots/de` und `Screenshots/en`.
Die Bilder einmal ansehen: Heute nicht leer, Überschrift vollständig, keine privaten Aufgaben,
Uhrzeit der Statusleiste nicht abgeschnitten.

## 3. Version 1.2 in App Store Connect anlegen

In **Apps → Anchorit** links unter **iOS-App** auf **+** → Version **1.2**; dasselbe unter
**macOS-App**. Je Plattform:

| Feld | Wert |
|---|---|
| Build | **29** (oder der neuere aus Schritt 1) |
| Werbetext, Beschreibung, Schlüsselwörter, Neu in dieser Version | aus `Metadata/de-DE` bzw. `Metadata/en-US` |
| Support-URL | `http://anchorit.me/support.html` (in beiden Sprachen) |
| Copyright | `2026 PerspektivWechsel UG` |
| Name / Untertitel | unverändert lassen: `Anchorit` / `Was diese Woche zählt`, englisch `Anchorit Weekly Planner` / `What matters this week` |
| Bildschirmfotos | je Sprache und Gerätegröße die neuen Bilder; die geerbten von 1.1 ersetzen. Reihenfolge wie die Dateinummern |
| Anmeldung erforderlich | Nein |
| Review-Notizen | `Metadata/review-notes.txt` (Deutsch und Englisch in einem Feld) |
| Kontakt | vorhandenen Review-Kontakt prüfen |
| Veröffentlichung | **Manuell** |

Ohne API-Schlüssel (Stand auf dem Mac) alles per Hand; mit Schlüssel übernehmen
`ruby Scripts/app-store.rb draft iOS 1.2 29`, `draft macOS 1.2 29` und
`media iOS 1.2 --replace` / `media macOS 1.2 --replace` dieselben Felder (außer Name, Untertitel,
Kontakt).

## 4. App-weite Angaben kurz bestätigen

Diese gelten für die App, nicht für die Version, und ändern sich mit 1.2 nicht. Nur ansehen:

- **App-Datenschutz:** „Keine Daten erhoben“. Das Widget liest nur ein Abbild im
  App-Group-Container auf dem Gerät, es kommt nichts hinzu.
- **Altersfreigabe:** Der Fragebogen ist seit 1.0 beantwortet; das Widget ändert keine Antwort.
- **Preise und Verfügbarkeit**, **EU-Händlerstatus:** wie veröffentlicht.
- **Datenschutz-URL:** `https://marcomeisen.github.io/anchor/datenschutz.html` einmal im
  privaten Browserfenster öffnen; ebenso die Support-URL.

## 5. Einreichen

Je Plattform **Zur Prüfung hinzufügen**, dann **Zur Prüfung einreichen**. Mit manueller
Veröffentlichung wartet die genehmigte Version auf deine Freigabe; iOS und macOS dann gemeinsam
mit **Diese Version veröffentlichen** freigeben.
