import Combine
import CoreData
import Foundation
import OSLog
import SwiftData
import WidgetKit

private let widgetSnapshotLog = Logger(subsystem: "com.marcomeisen.Anchor", category: "WidgetSnapshot")

/// Schreibt das Abbild für das Widget (`AnchorWidgetSnapshot`) und lädt dessen Zeitleiste neu.
///
/// Läuft wie die Erinnerungen: beim Start, nach jedem Speichern, nach Änderungen aus iCloud und
/// beim Tageswechsel, gebündelt über eine kurze Pause und immer auf einem **frischen Fetch**,
/// nicht auf dem `@Query`-Schnappschuss einer View. Es liest nur — keine Woche, kein Tag entsteht
/// hier. Geschrieben wird nur, wenn sich das Abbild geändert hat, damit das Widget nicht bei
/// jedem Speichern sein Budget an Neuladungen verbraucht.
///
/// Im Testlauf und im UI-Testmodus schreibt es nichts: der Testmodus hinterlässt nichts.
@MainActor
final class WidgetSnapshotCenter {
    static let shared = WidgetSnapshotCenter()

    private weak var container: ModelContainer?
    private var observers: [AnyCancellable] = []
    private var pending: Task<Void, Never>?
    private var lastWritten: AnchorWidgetSnapshot?

    private init() {}

    static var isInactiveInThisProcess: Bool { RitualReminderCenter.isInactiveInThisProcess }

    func start(container: ModelContainer) {
        guard !Self.isInactiveInThisProcess else { return }
        self.container = container
        if observers.isEmpty {
            let saves = NotificationCenter.default.publisher(for: ModelContext.didSave).map { _ in () }
            let remote = NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange).map { _ in () }
            let day = NotificationCenter.default.publisher(for: .NSCalendarDayChanged).map { _ in () }
            observers.append(
                saves.merge(with: remote, day)
                    .receive(on: RunLoop.main)
                    .sink { [weak self] in self?.refreshSoon() }
            )
        }
        refreshSoon(delay: .zero)
    }

    func refreshSoon(delay: Duration = .seconds(1)) {
        guard !Self.isInactiveInThisProcess else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    private func refresh(now: Date = Date()) {
        guard let context = container?.mainContext,
              let weeks = try? context.fetch(FetchDescriptor<Week>()) else { return }
        let snapshot = Self.snapshot(weeks: weeks.filter { !$0.isDeleted }, now: now)
        guard snapshot != lastWritten else { return }
        do {
            try snapshot.write()
            lastWritten = snapshot
            WidgetCenter.shared.reloadTimelines(ofKind: AnchorWidgetSnapshot.widgetKind)
        } catch {
            widgetSnapshotLog.error("Widget-Abbild nicht geschrieben: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Reine Rechnung aus dem Bestand — testbar ohne Dateisystem.
    static func snapshot(weeks: [Week], now: Date) -> AnchorWidgetSnapshot {
        let interval = AnkerCalendar.weekInterval(containing: now)
        let sheet = WeekSheet(monday: interval.monday, weeks: weeks, inbox: [], now: now, includesInbox: false)
        let anchors = sheet.anchorLanes.compactMap { lane -> AnchorWidgetSnapshot.Anchor? in
            guard let number = lane.number else { return nil }
            return AnchorWidgetSnapshot.Anchor(number: number, title: lane.title, done: lane.doneCount, total: lane.tasks.count)
        }
        let today = sheet.tasks(on: now)
        return AnchorWidgetSnapshot(
            isoYear: interval.isoYear,
            isoWeek: interval.isoWeek,
            weekLabel: AnkerDateFormat.calendarWeek(interval.isoWeek),
            anchors: anchors,
            todayOpen: today.filter { !$0.isDone }.count,
            todayTotal: today.count,
            todayKey: AnchorWidgetSnapshot.dayKey(now),
            isReviewed: sheet.week?.isReviewed ?? false,
            languageCode: AppLanguage.isGermanActive ? "de" : "en"
        )
    }
}
