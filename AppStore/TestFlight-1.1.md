# Anchorit 1.1 — TestFlight-Texte

Vorbereitet am 7. Dezember 2026 für iOS und macOS. Diese Texte beschreiben den zu prüfenden
Stand; sie sind kein Protokoll bestandener Gerätetests. Die tatsächlich hochgeladene Buildnummer
vor der Zuweisung an Tester in App Store Connect prüfen.

## Deutsch — Was getestet werden soll

```text
Bitte prüfe die überarbeitete Oberfläche von Anchorit 1.1 auf iPhone, iPad und Mac:

• Start und Navigation: Öffne Heute, Woche und Archiv. Starte die App erneut und prüfe die gespeicherte Startansicht.
• Wochenansicht: Wechsle zwischen „Nach Tag“ beziehungsweise „Raster“ und „Nach Anker“. Auf dem iPhone sollen Ankernamen auch ohne zugeordnete Aufgaben und bei eingeklappter Wochenübersicht sichtbar bleiben.
• Kleine Mac-Fenster: Verkleinere das Fenster. Prüfe lesbare Aufgaben, seitliches Scrollen des Rasters und die Zuordnung zu Anker und Tag.
• Erfassung: Lege eine Aufgabe wie „Testbericht #1 fr“ an. Prüfe die Vorschau sowie Anker und Tag nach dem Speichern. Teste auch die Auswahlmenüs und „Testaufgabe morgen“.
• Bearbeiten: Ordne eine Aufgabe einem Anker zu und ändere nur ihren Titel. Die Zuordnung soll erhalten bleiben. Prüfe außerdem bewusstes Wechseln und Entfernen des Ankers.
• iCloud: Verwende auf iPhone und Mac denselben Apple-Account und denselben TestFlight-Build mit aktiviertem iCloud-Abgleich. Lege einen Testanker mit Aufgabe an, prüfe beide in derselben Woche auf dem anderen Gerät und wiederhole den Vorgang in Gegenrichtung. Kontrolliere jeweils Titel, Anker und Tag.
• Diagnose: Das Wolkensymbol soll auf dem iPhone jederzeit erreichbar sein. Eine bestätigte Anmeldung allein bedeutet noch keinen abgeschlossenen Datenabgleich.

Bitte sende bei Auffälligkeiten die Geräte- und Betriebssystemversion, App-Version samt Buildnummer, die ausgeführten Schritte und das erwartete Ergebnis. Ein Screenshot ohne private Aufgaben hilft bei der Zuordnung.
```

## English — What to Test

```text
Please test the refreshed Anchorit 1.1 interface on iPhone, iPad and Mac:

• Launch and navigation: Open Today, Week and Archive. Relaunch the app and check the saved start view.
• Weekly view: Switch between By day or Grid and By anchor. On iPhone, anchor names should remain visible even without assigned tasks and with the weekly overview collapsed.
• Smaller Mac windows: Reduce the window size. Check task readability, horizontal grid scrolling and the correct anchor and day for each task.
• Capture: Add a task such as “Test report #1 fr”. Check the preview and the saved anchor and day. Also test the selection menus and “Test task tomorrow”.
• Editing: Assign a task to an anchor, then edit only its title. Its anchor assignment should remain unchanged. Also test deliberately switching and removing the anchor.
• iCloud: Use the same Apple Account and TestFlight build on iPhone and Mac, with iCloud sync enabled. Create a test anchor and task, check both in the same week on the other device, then repeat in the opposite direction. Check the title, anchor and day each time.
• Diagnostics: The cloud button should always be accessible on iPhone. A confirmed account connection alone does not confirm that all data has synced.

If something goes wrong, include your device and OS version, app version and build number, steps to reproduce and expected result. A screenshot without private tasks helps identify the issue.
```

## Zuordnung in App Store Connect

- Die beiden Abschnitte oben sind für „Was getestet werden soll“ am neuen TestFlight-Build
  vorgesehen. Sie werden vom bestehenden `draft`-Befehl nicht automatisch als TestFlight-Text übertragen.
- Öffentliche Versionshinweise stehen getrennt in [Updates/1.1.de-DE.txt](Updates/1.1.de-DE.txt)
  und [Updates/1.1.en-US.txt](Updates/1.1.en-US.txt).
- Beschreibung, Werbetext, Schlüsselwörter und App-Review-Notizen stehen in
  [Metadaten.md](Metadaten.md). Der [Release-Ablauf](Release.md) beschreibt die Übernahme.
- Eine externe TestFlight-Gruppe kann eine Beta-App-Prüfung erfordern; vorhandene Gruppen und
  Kontakte im Konto verwenden. Dieser Entwurf lädt keine Tester ein und versendet keine Nachrichten.
