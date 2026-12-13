# Neue Store-Screenshots für Anchorit 1.1

## Stand und Aufnahme

Die Bilder im eingecheckten Ordner `AppStore/Screenshots` stammen noch aus Version 1.0.
**Neue Bilder für 1.1 sind erst nach einem erfolgreichen nativen Aufnahmelauf vorhanden.**

Auf dem Mac im aktuellen Feature-Branch:

```bash
bash Scripts/release.sh prepare-store 1.1
```

Nur die Aufnahmen, ohne vorherige Release-Build-Prüfung:

```bash
bash Scripts/store-screenshots.sh all
```

Das Skript öffnet die tatsächliche App mit isolierten Demodaten, ohne den persönlichen Store
oder CloudKit zu verwenden. Die iOS-Bilder kommen aus eigens erzeugten Simulatoren; die
Mac-Bilder aus dem echten gerenderten App-Fenster. Das Erscheinungsbild ist hell; die
Simulatorstatusleiste zeigt 9:41 und 100 Prozent Batterie. Die Beispielwoche folgt dem Aufnahmetag.

## Formate und Umfang

| Dateipräfix | Gerät / Gruppe in App Store Connect | Pixel | Je Sprache |
|---|---|---:|---:|
| `iphone-` | iPhone mit Dynamic Island, mittlere Größe; iPhone 17 Pro | 1206 × 2622 | 6 |
| `iphone-large-` | iPhone mit Dynamic Island, große Größe; iPhone 17 Pro Max | 1320 × 2868 | 6 |
| `ipad-` | iPad Pro 13 Zoll | 2064 × 2752 | 6 |
| `mac-` | Mac, 16:10 | 1440 × 900 oder Retina 2880 × 1800 | 4 |

**22 Bilder pro Sprache, 44 insgesamt.** Die mittlere iPhone-Größe deckt die aktuell erforderliche
Gruppe ab; der große Satz aktualisiert auch die bisher verwendete große iPhone-Gruppe.
JPEG ohne Alphakanal. Die beiden Sprachen liegen getrennt unter `de` und `en`.
[Apple: akzeptierte Bildschirmgrößen](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)

## Reihenfolge iPhone und iPad

Die Bilder erzählen den Wochenablauf, und das erste erklärt das Konzept: höchstens vier Anker.
Wer im Store nur die ersten zwei sieht, weiß danach, was die App anders macht.

| Nr. | Dateiende | Inhalt | Überschrift im Bild |
|---:|---|---|---|
| 1 | `1-setzen.jpg` | Wochenanker festlegen | Höchstens vier Dinge, die diese Woche zählen. / Up to four things that matter this week. |
| 2 | `2-heute.jpg` | Heute, Anker und Tagesaufgaben | Dein Tag, verankert in deiner Woche. / Your day, anchored in your week. |
| 3 | `3-woche.jpg` | iPhone nach Tag; iPad Raster | Die ganze Woche auf einem Blatt. / Your whole week on one page. |
| 4 | `4-rueckblick.jpg` | Wochenrückblick | Am Sonntag entscheidest du, was gehalten hat. / On Sunday, you decide what held. |
| 5 | `5-woche-anker.jpg` | Woche nach Anker | Aufgaben, geordnet nach dem, was zählt. / Tasks, grouped by what matters. |
| 6 | `6-archiv.jpg` | Archiv | Dein Jahr in Wochen. / Your year in weeks. |

## Reihenfolge Mac

| Nr. | Dateiende | Inhalt | Überschrift im Bild |
|---:|---|---|---|
| 1 | `1-raster.jpg` | Wochenraster mit oberer Navigation | Die ganze Woche auf einem Blatt. |
| 2 | `2-heute.jpg` | Heute mit Ankern und Tagesaufgaben | Dein Tag, verankert in deiner Woche. |
| 3 | `3-woche-anker.jpg` | Aufgaben nach Anker | Aufgaben, geordnet nach dem, was zählt. |
| 4 | `4-archiv.jpg` | Archiv und Wochenübersicht | Dein Jahr in Wochen. |

## Überschriften

[Scripts/frame-screenshots.swift](../Scripts/frame-screenshots.swift) setzt die Überschrift über
jede Rohaufnahme: kühles Hellgrau, Tinte, Systemschrift halbfett, darunter die verkleinerte
Aufnahme mit einer Haarlinie. Die Pixelgröße bleibt die der Aufnahme, das Ergebnis ist JPEG ohne
Alphakanal. Die Texte stehen in `caption()` in [Scripts/store-screenshots.sh](../Scripts/store-screenshots.sh).
Die App selbst zeigt dieselbe Oberfläche wie im Bild; nur der Satz darüber kommt hinzu.

## Sichtprüfung nach der Aufnahme

Alle 44 Bilder öffnen, insbesondere die ersten drei Motive jeder Gruppe. Prüfen:

- Deutsch und Englisch stimmen mit der gewählten Lokalisierung überein; keine abgeschnittenen Anker- oder Navigationstexte.
- Auf dem iPhone ist die neue Ankerleiste in der Wochenansicht erkennbar.
- Die Mac-Bilder zeigen die neue obere Navigation und lesbare Aufgaben im Raster.
- Setzen und Rückblick zeigen das vorgesehene Blatt, keinen Ladezustand oder Systemdialog.
- Keine Tastatur, kein Cursor über wichtigen Inhalten und keine leeren Fenster statt der App.
- Beide iPhone-Größen enthalten dieselben sechs Motive; das iPad verwendet seine eigene Oberfläche.

Eine Aufnahme mit verdeckten Inhalten oder falschem Zustand am Capture-Ablauf korrigieren und
die Plattform erneut aufnehmen. Aufnahmen nicht durch Hochskalieren oder Austausch gegen ein
altes UI-Bild reparieren. Die Manifeste prüfen anschließend Quellstand und Datei-Hashes.

## Dateien übernehmen

Nach `prepare-store` liegen die fertigen Unterlagen unter `build/release/Store-1.1`.
In App Store Connect für **Version 1.1**, **Deutsch** und **Englisch (U.S.)** die jeweilige Gruppe
im Medienmanager öffnen, alte Platzierungen ersetzen und die Reihenfolge wie oben setzen.
Die API-Alternative ist in [Release.md](Release.md) beschrieben.

Die Vorbereitung in dieser Chat-Sitzung ersetzt nicht die noch ausstehende native Aufnahme
und Sichtprüfung. Ein erfolgreicher Dateicheck ist keine Geräteabnahme.
