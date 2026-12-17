import Foundation

/// Was das Widget zeigt: die Anker der laufenden Woche als kleines, festes Abbild.
///
/// **Das Widget liest keinen SwiftData-Store.** Der Store bleibt, wo er ist, und wird von genau
/// einem Prozess mit CloudKit gespiegelt. Ein zweiter Prozess (die Widget-Erweiterung), der
/// denselben Store öffnet, wäre ein neues Sync-Risiko; ein Umzug des Stores in den
/// App-Group-Container eine Migration mitten im Bestand. Stattdessen schreibt die App nach
/// jedem Speichern und jedem Import dieses Abbild als JSON in den gemeinsamen Container
/// (`WidgetSnapshotCenter`), und das Widget liest nur das.
///
/// Diese Datei gehört zu beiden Targets (Ordner `Shared/`).
nonisolated struct AnchorWidgetSnapshot: Codable, Equatable, Sendable {
    nonisolated struct Anchor: Codable, Equatable, Sendable, Identifiable {
        /// 1–4, wie in der App.
        var number: Int
        var title: String
        var done: Int
        var total: Int

        var id: Int { number }
        var isComplete: Bool { total > 0 && done == total }
    }

    /// Die Woche, für die das Abbild gilt. Ist sie vorbei, zeigt das Widget „Neue Woche"
    /// statt alter Anker.
    var isoYear: Int
    var isoWeek: Int
    /// „KW 50" bzw. „Week 50", in der Sprache der App geschrieben.
    var weekLabel: String
    var anchors: [Anchor]
    /// Offene Aufgaben mit dem heutigen Tag.
    var todayOpen: Int
    /// Alle Aufgaben mit dem heutigen Tag, erledigte eingeschlossen. Unterscheidet bei null
    /// offenen „alles erledigt" von „nichts geplant". Optional, weil ältere Abbilder ihn nicht
    /// tragen.
    var todayTotal: Int? = nil
    /// Der Tag, für den `todayOpen` gilt (`yyyy-MM-dd`).
    var todayKey: String
    var isReviewed: Bool
    /// „de" oder „en": die Sprache der App, damit das Widget dieselbe spricht.
    var languageCode: String

    static let fileName = "widget-snapshot.json"
    /// `kind` der Widget-Konfiguration; die App lädt genau diese Zeitleiste neu.
    static let widgetKind = "AnchoritAnchors"
    /// Info.plist-Schlüssel beider Targets. Der Wert kommt aus `ANCHORIT_APP_GROUP`:
    /// `group.com.marcomeisen.Anchor` auf iOS, Team-Präfix auf macOS.
    static let appGroupInfoKey = "AnchoritAppGroup"

    static var appGroupIdentifier: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: appGroupInfoKey) as? String,
              !value.isEmpty, !value.contains("$(") else { return nil }
        return value
    }

    static var fileURL: URL? {
        guard let identifier = appGroupIdentifier,
              let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
        else { return nil }
        return directory.appendingPathComponent(fileName)
    }

    static func load(from url: URL? = fileURL) -> AnchorWidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AnchorWidgetSnapshot.self, from: data)
    }

    func write(to url: URL? = Self.fileURL) throws {
        guard let url else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(self).write(to: url, options: .atomic)
    }

    /// ISO-Woche wie `AnkerCalendar` — das Widget hat keinen Zugriff auf die App-Typen.
    static func weekKey(containing date: Date) -> (isoYear: Int, isoWeek: Int) {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let components = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return (components.yearForWeekOfYear ?? 0, components.weekOfYear ?? 0)
    }

    static func dayKey(_ date: Date) -> String {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Gilt das Abbild noch für die Woche von `date`?
    func isCurrent(at date: Date) -> Bool {
        let key = Self.weekKey(containing: date)
        return key.isoYear == isoYear && key.isoWeek == isoWeek
    }
}
