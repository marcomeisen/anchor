# Anchorit 1.2 — TestFlight-Texte

Vorbereitet am 13. Dezember 2026 für iOS und macOS. Die Abschnitte gehören in „Was getestet
werden soll“ am neuen Build in App Store Connect. Die öffentlichen Versionshinweise stehen in
[Updates/1.2.de-DE.txt](Updates/1.2.de-DE.txt) und [Updates/1.2.en-US.txt](Updates/1.2.en-US.txt).

## Deutsch — Was getestet werden soll

```text
Danke fürs Testen von Anchorit 1.2. Neu sind vor allem das Widget und der Übergang vom Rückblick in die nächste Woche.

• Widget: Füge „Anker der Woche“ auf dem Home-Bildschirm (klein oder mittel), auf dem Sperrbildschirm oder auf dem Mac hinzu. Ändere in der App einen Anker oder hake eine Aufgabe ab. Das Widget soll kurz danach den neuen Stand zeigen.
• Rückblick: Öffne am Sonntag (oder über „Rückblick“) die laufende Woche, bewerte jeden Anker und tippe auf „Woche abschließen“. Es soll „Was zählt nächste Woche?“ erscheinen. Übernimm einen Vorschlag und prüfe in der nächsten Woche, ob mitgenommene Aufgaben an diesem Anker hängen.
• Erinnerungen: Auf „Heute“ fragt Anchorit einmal, ob es dich erinnern soll. Prüfe „Ja, erinnern“ und „Nein, danke“. Die Frage soll danach nicht wiederkommen.
• Erster Start: Lösche die App auf einem Testgerät und installiere sie neu. Zuerst kommen die Anker, dann die iCloud-Frage. Mit iCloud sollen vorhandene Anker von deinen anderen Geräten erscheinen, ohne dass doppelte entstehen.
• Erfassen: Probiere „Arzt anrufen morgen“, „Call tomorrow“, „Termin am 3. März“ und „Pick up Nov 24“. Datum und Titel sollen in beiden Sprachen stimmen.

Bitte sende bei Auffälligkeiten Gerät, Systemversion, Buildnummer, die Schritte und was du erwartet hast. Ein Screenshot ohne private Aufgaben hilft.
```

## English — What to Test

```text
Thanks for testing Anchorit 1.2. The main additions are the widget and the step from the weekly review into the next week.

• Widget: Add “Anchors of the week” to your Home Screen (small or medium), Lock Screen or Mac. Change an anchor or check off a task in the app. The widget should show the new state shortly afterwards.
• Review: On Sunday (or via Review), open the current week, rate each anchor and tap “Close week”. “What matters next week?” should appear. Carry over a suggestion and check next week that carried tasks are linked to that anchor.
• Reminders: On Today, Anchorit asks once whether to remind you. Try “Yes, remind me” and “No, thanks”. The question should not come back.
• First launch: Delete and reinstall the app on a test device. Anchors come first, then the iCloud question. With iCloud, anchors from your other devices should appear without duplicates.
• Capture: Try “Call tomorrow”, “Arzt anrufen morgen”, “Dentist on Dec 3” and “Pick up 24.11.”. Date and title should be right in both languages.

If something goes wrong, include your device, OS version, build number, steps and what you expected. A screenshot without private tasks helps.
```

## Ablauf für 1.2

```bash
ruby Scripts/app-store.rb status                 # höchste verwendete Buildnummer ablesen
bash Scripts/release.sh prepare-store 1.2        # Tests, Release-Builds, 44 Aufnahmen mit Überschrift
bash Scripts/release.sh archive 1.2 <Build>      # iOS und macOS, signiert, geprüft
bash Scripts/release.sh upload 1.2 <Build>       # nach App Store Connect / TestFlight
```

Neu für 1.2: Die App bettet die Widget-Erweiterung `com.marcomeisen.Anchor.Widget` ein und nutzt
die App Group `group.com.marcomeisen.Anchor` (iOS) bzw. `877KJ7CGCU.com.marcomeisen.Anchor`
(macOS). Die automatische Signierung legt Bundle-ID und App Group beim ersten Archiv an
(`-allowProvisioningUpdates`). Keine Modelländerung, also kein CloudKit-Schema-Deploy.
