import Foundation

/// Ein Tag, wie er in der Erfassung getippt wurde — noch ohne Bezug auf „jetzt".
///
/// Der Parser bleibt dadurch rein: „morgen" ist ein Versatz, kein Datum. Erst `resolve` macht
/// mit dem heutigen Tag ein Datum daraus.
enum CaptureDate: Equatable {
    /// Tage ab heute: 0 heute, 1 morgen, 2 übermorgen, n „in n Tagen".
    case relative(days: Int)
    /// Der Montag der nächsten Woche.
    case nextWeek
    /// Ein Kalendertag. Ohne Jahr das nächste Vorkommen ab heute — ein vergangenes Datum
    /// ohne Jahr meint das nächste Jahr (am 30.11. ist „24.11." also der 24.11. im Folgejahr).
    case calendar(day: Int, month: Int, year: Int?)
}

/// Die Sprache der Kürzel.
///
/// **Wochentagskürzel** gelten nur in der App-Sprache: „so" ist im Englischen ein Wort, „do" in
/// beiden. **Datumsangaben** dagegen gelten in beiden Sprachen (Entscheidung 2026-12-12): wer
/// Englisch eingestellt hat, kann trotzdem „morgen" oder „24.11." tippen, und auf Deutsch
/// funktionieren „tomorrow" und „Nov 24". Die App-Sprache wird zuerst gefragt; weil Datumswörter
/// nur am Anfang oder Ende der Zeile zählen, bleibt ein Satz wie „Ich ruf morgen nicht an" Titel.
enum CaptureLanguage: Equatable {
    case german
    case english

    static var current: CaptureLanguage { AppLanguage.isGermanActive ? .german : .english }

    /// Die andere Sprache — für Datumsangaben, die in beiden gelten.
    var other: CaptureLanguage { self == .german ? .english : .german }

    var weekdayTokens: [String: Int] {
        switch self {
        case .german: CaptureSyntax.germanWeekdayTokens
        case .english: CaptureSyntax.englishWeekdayTokens
        }
    }

    /// Wochentagskürzel, die zugleich gewöhnliche Wörter sind. Überschreibt ein späteres
    /// Datum sie, bleiben sie im Titel.
    var wordLikeWeekdayTokens: Set<String> {
        switch self {
        case .german: ["so"]
        case .english: ["we", "sat", "sun"]
        }
    }
}

/// Was in einer Erfassungszeile steht, nachdem die Kuerzel herausgelesen sind.
struct CaptureInput: Equatable {
    var title = ""
    /// `nil` heisst: keine Angabe, der Aufrufer setzt seine Vorgabe.
    var priority: Priority?
    /// 1 bis 4. Hoehere Zahlen sind keine Angabe, sondern Titeltext.
    var anchorNumber: Int?
    /// 1 = Montag bis 7 = Sonntag, nach ISO.
    var weekdayIndex: Int?
    /// „morgen", „in 3 Tagen", „24.11." — schließt `weekdayIndex` aus: das letzte gewinnt.
    var date: CaptureDate?

    var isEmpty: Bool { title.isEmpty }
}

/// Die aufgeloeste Absicht: welcher Tag, welche Prioritaet, welcher Anker.
struct CaptureTarget: Equatable {
    let date: Date
    let priority: Priority
    let anchorNumber: Int?
    /// Ein getippter Anker, der entfällt, weil der Tag in einer anderen Woche liegt — Anker
    /// gehören zu genau einer Woche (wie bei `TaskActions.move`).
    var droppedAnchorNumber: Int? = nil
}

/// Die Ein-Zeilen-Erfassung des Entwurfs: `Angebot pruefen !a #2 mi`.
///
/// Reiner Typ ohne View- und ohne Modellbezug, damit die Regeln pruefbar sind statt in einer
/// Ansicht zu verschwinden.
///
/// Zerlegt wird an Leerzeichen, nicht per Mustersuche im ganzen Text. Das ist der Grund, warum
/// „Somit" und „Modul" keinen Wochentag ergeben: ein Kuerzel muss ein **ganzes** Wort sein.
///
/// Die Reihenfolge ist frei (Entscheidung 2026-12-17): Wochentage und Datumsangaben zaehlen
/// **am Anfang oder am Ende** der Zeile — vor dem Titel oder nach ihm, beliebig gemischt mit
/// `#n` und `!x` (`morgen #2 Arzt anrufen`, `Bericht mi #2`, `#1 fr !a Angebot`). Nur mitten
/// im Satz zaehlen Woerter nicht: „so", „mo" und „morgen" sind auch Woerter, „Mach das so gut
/// wie moeglich" ist kein Sonntag und „Ich ruf morgen nicht an" bleibt Titel. Ein Kuerzel, das
/// zugleich ein Wort ist („so", „we", „sun"), zaehlt vorn nur, wenn ein weiteres Kuerzel folgt.
/// `#n`, `!x` und ein Datum aus Ziffern (`24.11.`) gelten ueberall, sie sind nie
/// Satzbestandteil.
///
/// Datumsangaben, in **beiden** Sprachen gültig, gleich welche eingestellt ist:
/// - Deutsch: `heute`, `morgen`, `übermorgen`, `nächste Woche` (Montag), `in 3 Tagen`,
///   `24.11.`, `24.11.2026`, `24.11.26`, `24. Nov`, `24. Dezember`. Ohne Jahr braucht das
///   numerische Datum den Schlusspunkt — „Kapitel 1.5" ist kein 1. Mai.
/// - Englisch: `today`, `tomorrow`, `next week` (Montag), `in 3 days`, `Nov 24`, `24 Nov`,
///   auch mit Jahr (`Nov 24 2026`). **Kein** `11/24`: Monat oder Tag zuerst hängt von der
///   Region ab, und eine stille falsche Vermutung wäre schlimmer als ein Titel mit Schrägstrich.
enum CaptureSyntax {
    /// Deutsche Wochentagskuerzel. Reihenfolge nach ISO, Montag ist 1.
    static let germanWeekdayTokens: [String: Int] = [
        "mo": 1, "di": 2, "mi": 3, "do": 4, "fr": 5, "sa": 6, "so": 7,
    ]

    /// Englische Kuerzel, zweistellig wie im Deutschen und dreistellig wie im Kalender.
    /// „do" fehlt mit Absicht: „things to do" waere sonst ein Donnerstag.
    static let englishWeekdayTokens: [String: Int] = [
        "mo": 1, "tu": 2, "we": 3, "th": 4, "fr": 5, "sa": 6, "su": 7,
        "mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6, "sun": 7,
    ]

    /// Die Kuerzel der Sprache, in der die App laeuft. Nie beide zugleich: „so" ist im
    /// Englischen ein Wort, „we" im Deutschen keins, aber „do" in beiden.
    static var weekdayTokens: [String: Int] {
        CaptureLanguage.current.weekdayTokens
    }

    static let defaultPriority: Priority = .b

    static var syntaxHelp: String { String(localized: "#1–#4 Anker · vorn oder hinten: morgen, Fr, 24.11.") }

    /// Die Auswahlmenüs schreiben dieselbe sichtbare Syntax wie die Tastatur. Das explizite
    /// Datum bzw. der Wochentag am Ende schützt auch Titel wie „Mach das so“: ohne diesen Abschluss würde ein
    /// erneutes Parsen das letzte Wort versehentlich als Sonntag behandeln.
    static func textForMenuSelection(
        _ input: CaptureInput,
        date: Date,
        anchorNumber: Int?,
        weekStart: Date,
        language: CaptureLanguage = .current
    ) -> String {
        let dateToken: String
        if AnkerCalendar.weekKey(containing: date) == AnkerCalendar.weekKey(containing: weekStart) {
            // Ein Menütag gehört zur angezeigten Woche, auch im Archiv oder nach dem
            // Weiterblättern. Kein verstecktes absolutes Datum als Vorgabe zurücklassen.
            let tokens = language == .german
                ? ["mo", "di", "mi", "do", "fr", "sa", "so"]
                : ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
            let index = (AnkerCalendar.iso.component(.weekday, from: date) + 5) % 7
            dateToken = tokens[index]
        } else {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: language == .german ? "de_DE" : "en_US_POSIX")
            formatter.calendar = AnkerCalendar.iso
            formatter.timeZone = AnkerCalendar.iso.timeZone
            formatter.dateFormat = language == .german ? "d.M.yyyy." : "MMM d yyyy"
            dateToken = formatter.string(from: date)
        }

        var parts = input.title.isEmpty ? [] : [input.title]
        if let priority = input.priority { parts.append("!\(priority.rawValue)") }
        if let anchorNumber { parts.append("#\(anchorNumber)") }
        parts.append(dateToken)
        return parts.joined(separator: " ")
    }

    /// Ein Kürzel vorn, mittendrin oder hinten, ein oder mehrere Wörter lang.
    private enum TailItem {
        case priority(Priority)
        case anchor(Int)
        case weekday(Int)
        case date(CaptureDate)
    }

    /// Zerlegt die Eingabe. Reihenfolge von Titel und Kuerzeln ist beliebig.
    ///
    /// Bei mehreren Kuerzeln derselben Art gewinnt das **letzte** und alle werden entfernt —
    /// ein Einzeiler wird beim Tippen korrigiert, und „die letzte Angabe gilt" ist dabei die
    /// Erwartung. Wochentag und Datum sind dabei **eine** Art: `Bericht fr morgen` ist morgen.
    /// Die Hinweiszeile zeigt vorher, was gewonnen hat.
    ///
    /// - Parameters:
    ///   - language: Bestimmt Datumswörter und, ohne `weekdayTokens`, die Wochentagskürzel.
    ///   - weekdayTokens: Abweichende Wochentagskürzel; `nil` nimmt die der Sprache.
    static func parse(
        _ raw: String,
        language: CaptureLanguage = .current,
        weekdayTokens: [String: Int]? = nil,
        now: Date = Date()
    ) -> CaptureInput {
        let weekdayTokens = weekdayTokens ?? language.weekdayTokens
        let referenceYear = AnkerCalendar.iso.component(.year, from: now)
        var input = CaptureInput()

        let rawTokens = raw.split(whereSeparator: \.isWhitespace)
        // Kleinschreibung in einer festen Unicode-Form: „Ü" kann als ein oder zwei Zeichen kommen.
        let lowered = rawTokens.map { $0.lowercased().precomposedStringWithCanonicalMapping }
        // Ein nachgestellter Punkt gehoert zur Abkuerzung („Mi."), nicht zum Kuerzel.
        let tokens = lowered.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }

        /// Das längste Kürzel, das genau bei `start` beginnt und vor `limit` endet.
        /// Mehrwortausdruecke („in 3 Tagen") zuerst, damit „in" nicht allein steht.
        func item(startingAt start: Int, before limit: Int) -> (item: TailItem, range: Range<Int>)? {
            guard start < limit else { return nil }
            for length in stride(from: min(3, limit - start), through: 1, by: -1) {
                let range = start..<(start + length)
                if let item = tailItem(tokens: Array(tokens[range]), lowered: Array(lowered[range]),
                                       language: language, weekdayTokens: weekdayTokens,
                                       referenceYear: referenceYear) {
                    return (item, range)
                }
            }
            return nil
        }

        func isWordLikeWeekday(_ entry: (item: TailItem, range: Range<Int>)) -> Bool {
            guard case .weekday = entry.item, entry.range.count == 1 else { return false }
            return language.wordLikeWeekdayTokens.contains(tokens[entry.range.lowerBound])
        }

        func isCalendarDayOrWeekday(_ item: TailItem) -> Bool {
            switch item {
            case .weekday, .date(.calendar): true
            default: false
            }
        }

        // Der Kuerzelschwanz, von hinten gelesen: ab `tailStart` stehen nur noch Kuerzel.
        var tail: [(item: TailItem, range: Range<Int>)] = []
        var tailStart = tokens.count
        scan: while tailStart > 0 {
            for length in stride(from: min(3, tailStart), through: 1, by: -1) {
                if let found = item(startingAt: tailStart - length, before: tailStart),
                   found.range.upperBound == tailStart {
                    tail.insert(found, at: 0)
                    tailStart -= length
                    continue scan
                }
            }
            break
        }

        // Der Kuerzelkopf, von vorn gelesen, bis zum Schwanz: `morgen Arzt anrufen`,
        // `#2 fr Bericht`, `am fr Sport`. „am"/„on" gehört vor einem Kalendertag oder Wochentag
        // zum Kopf.
        var head: [(item: TailItem, range: Range<Int>)] = []
        var headEnd = 0
        while headEnd < tailStart {
            if let found = item(startingAt: headEnd, before: tailStart) {
                head.append(found)
                headEnd = found.range.upperBound
            } else if datePrepositions.contains(tokens[headEnd]),
                      let found = item(startingAt: headEnd + 1, before: tailStart),
                      isCalendarDayOrWeekday(found.item) {
                head.append((found.item, headEnd..<found.range.upperBound))
                headEnd = found.range.upperBound
            } else {
                break
            }
        }
        // Ein Wochentagskürzel, das zugleich ein Wort ist, zählt vorn nur, wenn ein weiteres
        // Kürzel folgt: „So schnell wie möglich" bleibt Titel, „so #2 Bericht" ist Sonntag.
        while let last = head.last, isWordLikeWeekday(last) {
            head.removeLast()
            headEnd = last.range.lowerBound
        }

        // Dazwischen steht der Titel. `#n` und `!x` gelten auch hier, ebenso ein Datum aus
        // Ziffern und Punkten („24.11.") — es ist nie Satzbestandteil. Wörter wie „morgen"
        // oder „so" zählen mitten im Satz nicht: „Ich ruf morgen nicht an" bleibt Titel.
        var middle: [(item: TailItem, range: Range<Int>)] = []
        var titleIndices: [Int] = []
        for index in headEnd..<tailStart {
            let token = tokens[index]
            if let priority = priority(from: token) {
                middle.append((.priority(priority), index..<(index + 1)))
            } else if let anchor = anchorNumber(from: token) {
                middle.append((.anchor(anchor), index..<(index + 1)))
            } else if lowered[index].allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
                      let numericDate = Self.date(from: [token], lowered: [lowered[index]], language: language,
                                                  referenceYear: referenceYear) {
                // „Termin am 24.11. beim Arzt": die Präposition fällt mit dem Datum weg.
                if titleIndices.count > 1, titleIndices.last == index - 1,
                   datePrepositions.contains(tokens[index - 1]),
                   !(index >= 2 && tokens[index - 2].allSatisfy(\.isNumber)) {
                    titleIndices.removeLast()
                }
                middle.append((.date(numericDate), index..<(index + 1)))
            } else {
                titleIndices.append(index)
            }
        }

        // „Termin am 3. März", „Sport am fr", „Call on Dec 3": die Präposition gehört zur
        // Datumsangabe, nicht zum Titel. Nur vor einem Kalendertag oder Wochentag — „am Morgen"
        // ist eine Tageszeit — und nicht nach einer Zahl („9 am Dec 3" ist eine Uhrzeit).
        if titleIndices.count > 1, tailStart > 0,
           titleIndices.last == tailStart - 1,
           datePrepositions.contains(tokens[tailStart - 1]),
           !(tailStart >= 2 && tokens[tailStart - 2].allSatisfy(\.isNumber)),
           tail.contains(where: { isCalendarDayOrWeekday($0.item) }) {
            titleIndices.removeLast()
        }

        // In Lesereihenfolge: bei mehreren Angaben derselben Art gewinnt die letzte, gleich ob
        // sie vorn, mittendrin oder hinten steht.
        let items = head + middle + tail

        // Ein überschriebener Wochentag, der zugleich ein gewöhnliches Wort ist („so", „we"),
        // war vermutlich Satzteil: „Mach das so morgen" meint morgen, und „so" gehört zum Titel.
        // Ein überschriebenes echtes Kürzel („Bericht morgen fr") bleibt Korrektur und fällt weg.
        let lastDayIndex = items.lastIndex { entry in
            switch entry.item {
            case .weekday, .date: true
            default: false
            }
        }
        for (index, entry) in items.enumerated() where index != lastDayIndex && isWordLikeWeekday(entry) {
            titleIndices.append(entry.range.lowerBound)
        }

        for (item, _) in items {
            switch item {
            case .priority(let priority): input.priority = priority
            case .anchor(let anchor): input.anchorNumber = anchor
            case .weekday(let weekday):
                input.weekdayIndex = weekday
                input.date = nil
            case .date(let date):
                input.date = date
                input.weekdayIndex = nil
            }
        }

        input.title = titleIndices.sorted().map { String(rawTokens[$0]) }.joined(separator: " ")
        return input
    }

    /// Erkennt genau die gegebenen Woerter als **ein** Kuerzel — oder gar nicht.
    private static func tailItem(
        tokens: [String],
        lowered: [String],
        language: CaptureLanguage,
        weekdayTokens: [String: Int],
        referenceYear: Int
    ) -> TailItem? {
        if tokens.count == 1 {
            let token = tokens[0]
            if let priority = priority(from: token) { return .priority(priority) }
            if let anchor = anchorNumber(from: token) { return .anchor(anchor) }
            if let weekday = weekdayTokens[token] { return .weekday(weekday) }
        }
        return date(from: tokens, lowered: lowered, language: language, referenceYear: referenceYear).map(TailItem.date)
    }

    // MARK: - Datumswörter

    /// Steht direkt vor einem Datum und fällt mit ihm weg.
    private static let datePrepositions: Set<String> = ["am", "on"]

    private static let germanRelativeWords: [String: Int] = [
        "heute": 0, "morgen": 1, "übermorgen": 2, "uebermorgen": 2,
    ]

    private static let englishRelativeWords: [String: Int] = [
        "today": 0, "tomorrow": 1,
    ]

    /// Monatsnamen beider Sprachen in einer Tafel: „24 Nov", „Dec 3", „24. Dez", „3. März".
    /// Kein Name bedeutet in der anderen Sprache einen anderen Monat.
    private static let monthNames: [String: Int] = [
        "jan": 1, "january": 1, "januar": 1, "jän": 1, "jänner": 1,
        "feb": 2, "february": 2, "februar": 2,
        "mar": 3, "march": 3, "mär": 3, "märz": 3, "maerz": 3,
        "apr": 4, "april": 4,
        "may": 5, "mai": 5,
        "jun": 6, "june": 6, "juni": 6,
        "jul": 7, "july": 7, "juli": 7,
        "aug": 8, "august": 8,
        "sep": 9, "sept": 9, "september": 9,
        "oct": 10, "october": 10, "okt": 10, "oktober": 10,
        "nov": 11, "november": 11,
        "dec": 12, "december": 12, "dez": 12, "dezember": 12,
    ]

    /// Höchster Versatz für „in n Tagen" — „in 2026 Tagen" ist eher eine Jahreszahl.
    private static let maxRelativeDays = 365

    /// `tokens` ohne Punkte an den Raendern, `lowered` mit — der Schlusspunkt unterscheidet
    /// „24.11." von einer Dezimalzahl.
    private static func date(from tokens: [String], lowered: [String], language: CaptureLanguage, referenceYear: Int) -> CaptureDate? {
        guard let date = rawDate(from: tokens, lowered: lowered, language: language) else { return nil }
        // Ein Jahr weit weg von heute ist eher eine Versionsnummer: „Release 1.2.10" ist nicht
        // der 1. Februar 2010, „Patch 3.1.24" nicht der 3. Januar 2024.
        if case .calendar(_, _, let year?) = date, !yearWindow(around: referenceYear).contains(year) { return nil }
        return date
    }

    /// Die Jahre, die eine Erfassung meinen kann: das vorige bis fünf Jahre voraus.
    static func yearWindow(around year: Int) -> ClosedRange<Int> { (year - 1)...(year + 5) }

    /// Erst die App-Sprache, dann die andere: Datumsangaben gelten in beiden.
    private static func rawDate(from tokens: [String], lowered: [String], language: CaptureLanguage) -> CaptureDate? {
        rawDate(from: tokens, lowered: lowered, only: language)
            ?? rawDate(from: tokens, lowered: lowered, only: language.other)
    }

    private static func rawDate(from tokens: [String], lowered: [String], only language: CaptureLanguage) -> CaptureDate? {
        switch (language, tokens.count) {
        case (.german, 1):
            if let days = germanRelativeWords[tokens[0]] { return .relative(days: days) }
            return germanNumericDate(lowered[0])
        case (.german, 2):
            if ["nächste", "naechste"].contains(tokens[0]) && tokens[1] == "woche" { return .nextWeek }
            // „24. Nov" und „3. März" liest der englische Zweig mit: Punkte sind in `tokens`
            // schon entfernt, und die Monatstafel kennt beide Sprachen.
            return nil
        case (.german, 3):
            guard tokens[0] == "in", ["tag", "tagen"].contains(tokens[2]) else { return nil }
            return relativeDays(tokens[1])
        case (.english, 1):
            return englishRelativeWords[tokens[0]].map { .relative(days: $0) }
        case (.english, 2):
            if tokens == ["next", "week"] { return .nextWeek }
            return englishMonthDay(tokens[0], tokens[1], year: nil)
        case (.english, 3):
            if tokens[0] == "in", ["day", "days"].contains(tokens[2]) { return relativeDays(tokens[1]) }
            guard tokens[2].count == 4, let year = Int(tokens[2]) else { return nil }
            return englishMonthDay(tokens[0], tokens[1], year: year)
        default:
            return nil
        }
    }

    private static func relativeDays(_ token: String) -> CaptureDate? {
        guard token.allSatisfy(\.isASCII), let days = Int(token), (0...maxRelativeDays).contains(days) else { return nil }
        return .relative(days: days)
    }

    /// `24.11.`, `24.11.2026`, `24.11.26`. Ohne Jahr nur mit Schlusspunkt.
    private static func germanNumericDate(_ token: String) -> CaptureDate? {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let numbers: [String]
        switch parts.count {
        case 3 where parts[2].isEmpty:                     // „24.11."
            numbers = [parts[0], parts[1]]
        case 3:                                            // „24.11.2026"
            numbers = parts
        case 4 where parts[3].isEmpty:                     // „24.11.2026."
            numbers = Array(parts.prefix(3))
        default:
            return nil
        }
        guard numbers.allSatisfy({ !$0.isEmpty && $0.count <= 4 && $0.allSatisfy(\.isASCII) && Int($0) != nil }),
              numbers[0].count <= 2, numbers[1].count <= 2 else { return nil }
        let day = Int(numbers[0])!, month = Int(numbers[1])!
        var year: Int?
        if numbers.count == 3 {
            switch numbers[2].count {
            case 2: year = 2000 + Int(numbers[2])!
            case 4: year = Int(numbers[2])!
            default: return nil
            }
        }
        return validated(day: day, month: month, year: year)
    }

    /// `Nov 24`, `24 Nov`, `November 24th`.
    private static func englishMonthDay(_ first: String, _ second: String, year: Int?) -> CaptureDate? {
        if let month = monthNames[first], let day = ordinalDay(second) {
            return validated(day: day, month: month, year: year)
        }
        if let day = ordinalDay(first), let month = monthNames[second] {
            return validated(day: day, month: month, year: year)
        }
        return nil
    }

    private static func ordinalDay(_ token: String) -> Int? {
        var digits = token
        for suffix in ["st", "nd", "rd", "th"] where digits.hasSuffix(suffix) {
            digits.removeLast(suffix.count)
            break
        }
        guard (1...2).contains(digits.count), digits.allSatisfy(\.isASCII), let day = Int(digits) else { return nil }
        return day
    }

    /// Nur Tage, die es gibt: „31.02." bleibt Titeltext. Ohne Jahr gilt ein Schaltjahr, damit
    /// der 29.02. erkannt wird; `resolve` sucht dann das nächste Jahr, das ihn hat.
    private static func validated(day: Int, month: Int, year: Int?) -> CaptureDate? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        guard calendarDate(day: day, month: month, year: year ?? 2028) != nil else { return nil }
        return .calendar(day: day, month: month, year: year)
    }

    /// Mitternacht des Tages oder `nil`, wenn es ihn nicht gibt (kein Überlauf in den März).
    private static func calendarDate(day: Int, month: Int, year: Int) -> Date? {
        let calendar = AnkerCalendar.iso
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        return calendar.startOfDay(for: date)
    }

    /// `!a`, `!B`, `!c`. Alles andere hinter dem Ausrufezeichen bleibt Titeltext — eine stille
    /// Vermutung waere schlechter als ein sichtbar nicht erkanntes Kuerzel.
    private static func priority(from token: String) -> Priority? {
        guard token.count == 2, token.hasPrefix("!") else { return nil }
        return Priority(rawValue: String(token.dropFirst()))
    }

    /// `#1` bis `#4`. `#0`, `#5`, `#12` und `#` bleiben **woertlich** im Titel: der Nutzer
    /// sieht dann, dass nichts passiert ist, statt eine Zahl zu verlieren.
    private static func anchorNumber(from token: String) -> Int? {
        guard token.count == 2, token.hasPrefix("#"),
              let value = Int(token.dropFirst()), (1...4).contains(value) else {
            return nil
        }
        return value
    }

    /// Loest die Eingabe gegen die angezeigte Woche auf.
    ///
    /// Ein Wochentagskuerzel bezieht sich immer auf die Woche, die gerade offen ist — nicht auf
    /// „den naechsten Mittwoch". Ein Datum („morgen", „24.11.") bezieht sich auf `now` und darf
    /// in eine andere Woche zeigen; ein getippter Anker entfällt dann (`droppedAnchorNumber`),
    /// denn Anker gehören zu genau einer Woche. Ohne Angabe bleibt es beim gewaehlten Tag.
    static func resolve(_ input: CaptureInput, weekStart: Date, fallbackDate: Date, now: Date = Date()) -> CaptureTarget {
        let date: Date
        if let captured = input.date {
            date = self.date(for: captured, now: now) ?? fallbackDate
        } else if let weekday = input.weekdayIndex {
            let monday = AnkerCalendar.weekInterval(containing: weekStart).monday
            date = AnkerCalendar.iso.date(byAdding: .day, value: weekday - 1, to: monday) ?? fallbackDate
        } else {
            date = fallbackDate
        }

        var anchorNumber = input.anchorNumber
        var dropped: Int?
        if let anchor = anchorNumber,
           AnkerCalendar.weekKey(containing: date) != AnkerCalendar.weekKey(containing: weekStart) {
            anchorNumber = nil
            dropped = anchor
        }

        return CaptureTarget(
            date: date,
            priority: input.priority ?? defaultPriority,
            anchorNumber: anchorNumber,
            droppedAnchorNumber: dropped
        )
    }

    /// Der Kalendertag einer Datumsangabe, Mitternacht in dieser Zone.
    static func date(for captured: CaptureDate, now: Date) -> Date? {
        let calendar = AnkerCalendar.iso
        let today = calendar.startOfDay(for: now)
        switch captured {
        case .relative(let days):
            return calendar.date(byAdding: .day, value: days, to: today)
        case .nextWeek:
            let monday = AnkerCalendar.weekInterval(containing: today).monday
            return calendar.date(byAdding: .day, value: 7, to: monday)
        case .calendar(let day, let month, let year?):
            return calendarDate(day: day, month: month, year: year)
        case .calendar(let day, let month, nil):
            // Das nächste Vorkommen ab heute; der 29.02. wartet bis zum nächsten Schaltjahr.
            let thisYear = calendar.component(.year, from: today)
            for year in thisYear...(thisYear + 8) {
                if let date = calendarDate(day: day, month: month, year: year), date >= today {
                    return date
                }
            }
            return nil
        }
    }

    /// Die Zeile unter dem Eingabefeld.
    ///
    /// Zeigt immer den **aufgeloesten** Stand, also mit den wirksamen Vorgaben, nicht nur das
    /// Getippte. Sonst waere nicht erkennbar, wo die Aufgabe ohne weitere Angabe landet.
    static func hint(raw: String, target: CaptureTarget?, anchorCount: Int, language: CaptureLanguage = .current, now: Date = Date()) -> String {
        let input = parse(raw, language: language, now: now)

        guard !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return syntaxHelp }
        guard let target else { return syntaxHelp }
        guard !input.isEmpty else { return String(localized: "nur Kürzel — Titel fehlt") }

        // „Blatt" zeigt keine Prioritaetsstufen. Die Hinweiszeile nennt sie nur, wenn sie
        // ausdruecklich getippt wurde — sonst verschwaende `!a` spurlos aus dem Titel.
        // Liegt der Tag in einem anderen Jahr, steht das Jahr dabei — sonst sähe „Do, 24.11."
        // nach dieser Woche aus.
        let calendar = AnkerCalendar.iso
        let otherYear = calendar.component(.year, from: target.date) != calendar.component(.year, from: now)
        var parts = [otherYear
            ? AnkerDateFormat.weekdayShortCommaDayMonthYear(target.date)
            : AnkerDateFormat.weekdayShortCommaDayMonth(target.date)]
        if let priority = input.priority {
            parts.append(priority == .a ? String(localized: "wichtig") : String(localized: "Prio \(priority.label)"))
        }

        if let anchor = target.anchorNumber {
            parts.append(anchor <= anchorCount ? String(localized: "Anker \(anchor)") : String(localized: "Anker \(anchor) gibt es nicht"))
        } else if target.droppedAnchorNumber != nil {
            parts.append(String(localized: "ohne Anker — andere Woche"))
        } else {
            parts.append(String(localized: "ohne Anker"))
        }

        return "→ " + parts.joined(separator: " · ")
    }
}
