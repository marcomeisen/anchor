# Übergabe an Codex auf dem Mac

Diesen Auftrag in Codex öffnen, während das lokale Repository **marcomeisen/anchor** als Projekt
ausgewählt ist. Codex braucht Zugriff auf den Mac mit Xcode; ein weiterer Linux-Cloud-Lauf kann
die nativen Aufnahmen und Archive nicht erstellen.

## Kopierfertiger Auftrag

```text
Bereite Anchorit Version 1.1 für iOS und macOS zur Verteilung in App Store Connect vor.
Arbeite im Branch feature/ui-modernisierung-ios-macos und lies AGENTS.md,
AppStore/Release.md, AppStore/Screenshots-1.1.md und AppStore/TestFlight-1.1.md.
Erhalte lokale Änderungen und aktualisiere den Branch ohne Force-Reset.

Store-Texte DE/EN, neue Aufnahmeautomation und Uploadskripte sind vorbereitet.
Die bisher eingecheckten Store-JPEGs zeigen noch Version 1.0. Erstelle echte neue
Aufnahmen auf diesem Mac mit:

  bash Scripts/release.sh prepare-store 1.1

Behebe konkret auftretende Build- oder Aufnahmefehler. Prüfe danach alle 44 Bilder
visuell: zwei iPhone-Größen, iPad und Mac, jeweils DE/EN. Achte besonders auf die
Ankerleiste im iPhone-Wochenbild und die neue obere Mac-Navigation. Nutze nur die
isolierten Demodaten; keine privaten Exporte oder Aufgaben als Store-Inhalt.

Prüfe in App Store Connect den aktuell höchsten verwendeten Build. Das Projekt
ist auf 1.1 (26) vorbereitet; 26 darf nur verwendet werden, wenn noch unbenutzt.
Xcode Cloud hat einen eigenen Zähler. Erstelle neue signierte Archive für beide
Plattformen und prüfe Version, Build und CloudKit-Production-Berechtigungen.
Verwende bei geänderten Quellen keine vorhandenen älteren Archive weiter.

Bereite die beiden bearbeitbaren 1.1-Versionsentwürfe mit den fertigen Texten,
neuen Screenshots und manueller Veröffentlichung vor, soweit der lokale Zugang
und ein verarbeiteter, verwendbarer Build vorliegen. Verwende die dokumentierten
draft- und media --replace-Befehle oder App Store Connect. Prüfe die Ergebnisse
im Konto. Fehlende Zugänge konkret benennen; keine Schlüssel in Chat oder Git.

Die TestFlight-Abnahme umfasst Ankerzuordnung nach reiner Titeländerung und einen
tatsächlichen Abgleich von Testanker und Aufgabe zwischen Mac und iPhone in
beide Richtungen. Verwechsle eine grüne Statusanzeige nicht mit dieser Prüfung.

Liefere den fertigen Ordner build/release/Store-1.1, eine Übersicht der wirklich
ausgeführten Prüfungen und den konkreten Stand beider Store-Entwürfe. Erzeuge
keinen release-Tag und löse App Review oder öffentliche Veröffentlichung erst
nach Freigabe des fertig geprüften Entwurfs aus.
```

## Erwartetes Ergebnis

- Neue native Screenshots mit Herkunftsnachweisen und abgeschlossener Sichtprüfung.
- Kopierfertige Store-Texte in `build/release/Store-1.1/Metadata`.
- Frische Archive mit einer noch unbenutzten Buildnummer.
- Wenn Zugang und verarbeiteter Build vorhanden sind: beide 1.1-Entwürfe aktualisiert.
- Verbleibende Geräte- oder Kontoschritte klar benannt; keine pauschale Release-Freigabe ohne Prüfung.
