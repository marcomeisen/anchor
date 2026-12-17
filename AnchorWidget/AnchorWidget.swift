import SwiftUI
import WidgetKit

// Das Widget von Anchorit: die Anker dieser Woche auf dem Home- und Sperrbildschirm (iOS) bzw.
// auf dem Schreibtisch und in der Mitteilungszentrale (macOS).
//
// Es liest nur das Abbild, das die App schreibt (`AnchorWidgetSnapshot`, Ordner `Shared/`), und
// hat keine Aktionen: ein Tippen öffnet „Heute". Gestaltet wie „Blatt": Tinte auf Hellgrau, die
// Nummer statt einer Farbe, und Blau nur für „erledigt".

@main
struct AnchoritWidgetBundle: WidgetBundle {
    var body: some Widget {
        AnchorsWidget()
    }
}

struct AnchorsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AnchorWidgetSnapshot.widgetKind, provider: AnchorsProvider()) { entry in
            AnchorsWidgetView(entry: entry)
                .containerBackground(for: .widget) { WidgetPalette.ground }
        }
        .configurationDisplayName("Anker der Woche")
        .description("Was diese Woche zählt, immer im Blick.")
        .supportedFamilies(Self.families)
    }

    private static var families: [WidgetFamily] {
#if os(iOS)
        [.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline]
#else
        [.systemSmall, .systemMedium]
#endif
    }
}

// MARK: - Zeitleiste

struct AnchorsEntry: TimelineEntry {
    let date: Date
    let snapshot: AnchorWidgetSnapshot?

    /// Das Abbild gilt nur in seiner Woche. Danach (App seit Sonntag nicht geöffnet) zeigt das
    /// Widget „Neue Woche" statt der alten Anker.
    var currentSnapshot: AnchorWidgetSnapshot? {
        guard let snapshot, snapshot.isCurrent(at: date) else { return nil }
        return snapshot
    }

    /// „Heute offen" gilt nur am Tag, an dem die App es geschrieben hat.
    var todayOpen: Int? {
        guard let snapshot = currentSnapshot, snapshot.todayKey == AnchorWidgetSnapshot.dayKey(date) else { return nil }
        return snapshot.todayOpen
    }

    /// Bei null offenen: Gab es heute Aufgaben, ist alles erledigt; sonst war nichts geplant.
    /// Ältere Abbilder ohne Gesamtzahl gelten als „nichts geplant" — die ruhigere Lesart.
    var isTodayDone: Bool {
        guard todayOpen == 0, let total = currentSnapshot?.todayTotal else { return false }
        return total > 0
    }
}

struct AnchorsProvider: TimelineProvider {
    func placeholder(in context: Context) -> AnchorsEntry {
        AnchorsEntry(date: Date(), snapshot: .preview)
    }

    func getSnapshot(in context: Context, completion: @escaping (AnchorsEntry) -> Void) {
        let stored = AnchorWidgetSnapshot.load()
        completion(AnchorsEntry(date: Date(), snapshot: context.isPreview && stored == nil ? .preview : stored))
    }

    /// Ein Eintrag jetzt, einer um Mitternacht (der Tag wechselt) und einer am nächsten
    /// Montag (die Woche wechselt). Neue Inhalte kommen über `reloadTimelines` aus der App.
    func getTimeline(in context: Context, completion: @escaping (Timeline<AnchorsEntry>) -> Void) {
        let now = Date()
        let snapshot = AnchorWidgetSnapshot.load()
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .current
        var dates = [now]
        if let midnight = calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0), matchingPolicy: .nextTime) {
            dates.append(midnight)
        }
        if let monday = calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, weekday: 2), matchingPolicy: .nextTime),
           !dates.contains(monday) {
            dates.append(monday)
        }
        let entries = dates.sorted().map { AnchorsEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

// MARK: - Farben

/// Die Werte von `AnkerColor` (hell/dunkel). Das Widget hat keinen Zugriff auf das App-Modul;
/// eine Abweichung hier ist ein Fehler.
enum WidgetPalette {
    static let ground = Color(light: (0xEE, 0xEF, 0xF1), dark: (0x11, 0x13, 0x17))
    static let ink = Color(light: (0x14, 0x16, 0x1A), dark: (0xF2, 0xF3, 0xF5))
    static let inkSecond = Color(light: (0x4A, 0x4F, 0x57), dark: (0xB4, 0xB8, 0xBF))
    /// `accentInk`: das Blau für Schrift, mit zugesichertem Kontrast in beiden Modi.
    static let accent = Color(light: (0x23, 0x33, 0x8A), dark: (0xA9, 0xB4, 0xFF))
}

private extension Color {
    init(light: (Int, Int, Int), dark: (Int, Int, Int)) {
#if os(iOS)
        self.init(uiColor: UIColor { traits in
            let c = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: 1)
        })
#else
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(c.0) / 255, green: CGFloat(c.1) / 255, blue: CGFloat(c.2) / 255, alpha: 1)
        })
#endif
    }
}

// MARK: - Ansicht

struct AnchorsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AnchorsEntry

    var body: some View {
        content
            .widgetURL(URL(string: "anchorit://today"))
            .environment(\.locale, Locale(identifier: entry.snapshot?.languageCode ?? Locale.current.identifier))
    }

    @ViewBuilder
    private var content: some View {
        switch family {
#if os(iOS)
        case .accessoryInline:
            inline
        case .accessoryRectangular:
            rectangular
#endif
        default:
            system
        }
    }

    // MARK: Home- und Schreibtisch

    private var system: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 8) {
            header
            if let snapshot = entry.currentSnapshot, !snapshot.anchors.isEmpty {
                ForEach(snapshot.anchors) { anchor in
                    anchorRow(anchor)
                }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            if let snapshot = entry.currentSnapshot {
                Text(verbatim: snapshot.weekLabel)
            } else {
                Text("Diese Woche")
            }
            Spacer(minLength: 4)
            if let open = entry.todayOpen, family != .systemSmall {
                if open > 0 {
                    Text("Heute \(open) offen")
                } else if entry.isTodayDone {
                    Text("Heute alles erledigt")
                } else {
                    Text("Heute nichts geplant")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(WidgetPalette.inkSecond)
    }

    private func anchorRow(_ anchor: AnchorWidgetSnapshot.Anchor) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(verbatim: "\(anchor.number)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(anchor.isComplete ? WidgetPalette.accent : WidgetPalette.ink)
                .frame(width: 12, alignment: .leading)
            Text(verbatim: anchor.title)
                .font(family == .systemSmall ? .footnote : .subheadline)
                .foregroundStyle(WidgetPalette.ink)
                .lineLimit(1)
            if family != .systemSmall {
                Spacer(minLength: 4)
                if anchor.total > 0 {
                    Text("\(anchor.done) von \(anchor.total)")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(anchor.isComplete ? WidgetPalette.accent : WidgetPalette.inkSecond)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Was zählt diese Woche?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(WidgetPalette.ink)
            Text("Tippe, um deine Anker zu setzen.")
                .font(.caption)
                .foregroundStyle(WidgetPalette.inkSecond)
        }
    }

    // MARK: Sperrbildschirm

#if os(iOS)
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let snapshot = entry.currentSnapshot, !snapshot.anchors.isEmpty {
                ForEach(snapshot.anchors.prefix(3)) { anchor in
                    HStack(spacing: 4) {
                        Text(verbatim: "\(anchor.number)").fontWeight(.semibold).monospacedDigit()
                        Text(verbatim: anchor.title).lineLimit(1)
                    }
                }
                if snapshot.anchors.count > 3 {
                    Text("und \(snapshot.anchors.count - 3) weitere")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Was zählt diese Woche?").fontWeight(.semibold)
                Text("Anker setzen")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var inline: some View {
        if let snapshot = entry.currentSnapshot, !snapshot.anchors.isEmpty {
            if let open = entry.todayOpen, open > 0 {
                Text("Anker: \(snapshot.anchors.count) · heute \(open) offen")
            } else if entry.isTodayDone {
                Text("Anker: \(snapshot.anchors.count) · heute alles erledigt")
            } else {
                Text("Anker diese Woche: \(snapshot.anchors.count)")
            }
        } else {
            Text("Was zählt diese Woche?")
        }
    }
#endif
}

// MARK: - Vorschau

extension AnchorWidgetSnapshot {
    /// Für die Widget-Galerie, solange die App noch nichts geschrieben hat.
    static var preview: AnchorWidgetSnapshot {
        let key = weekKey(containing: Date())
        let german = Locale.current.language.languageCode?.identifier == "de"
        return AnchorWidgetSnapshot(
            isoYear: key.isoYear,
            isoWeek: key.isoWeek,
            weekLabel: german ? "KW \(key.isoWeek)" : "Week \(key.isoWeek)",
            anchors: [
                Anchor(number: 1, title: german ? "Präsentation am Donnerstag" : "Thursday's presentation", done: 2, total: 3),
                Anchor(number: 2, title: german ? "Wieder laufen gehen" : "Start running again", done: 1, total: 3),
            ],
            todayOpen: 2,
            todayTotal: 3,
            todayKey: dayKey(Date()),
            isReviewed: false,
            languageCode: german ? "de" : "en"
        )
    }
}

#if DEBUG
#Preview(as: .systemMedium) {
    AnchorsWidget()
} timeline: {
    AnchorsEntry(date: .now, snapshot: .preview)
    AnchorsEntry(date: .now, snapshot: nil)
}
#endif
