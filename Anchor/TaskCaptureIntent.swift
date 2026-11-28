import AppIntents
import Foundation
import SwiftData

struct TaskCaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Aufgabe erfassen"
    static let description = IntentDescription("Legt eine Aufgabe in Anchorit an. Sage zum Beispiel am Ende „morgen“, um sie für morgen einzuplanen.")
    static let supportedModes: IntentModes = .background

    @Parameter(title: "Aufgabe", requestValueDialog: "Wie lautet die Aufgabe?")
    var entry: String

    static var parameterSummary: some ParameterSummary {
        Summary("Aufgabe \(\.$entry) erfassen")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: AppSettingsKey.hasCompletedOnboarding) || CloudSyncPreference.hasBeenChosen() else {
            throw CaptureFailure.setupRequired
        }

        let now = Date()
        let input = CaptureSyntax.parse(entry, now: now)
        guard !input.isEmpty else {
            throw $entry.needsValueError("Wie lautet die Aufgabe?")
        }

        let weekStart = AnkerCalendar.weekInterval(containing: now).monday
        let target = CaptureSyntax.resolve(input, weekStart: weekStart, fallbackDate: now)
        let key = AnkerCalendar.weekKey(containing: target.date)
        let year = key.isoYear
        let week = key.isoWeek

        // Ein eigener Kontext hält die Erfassung von offenen Änderungen im Fenster getrennt.
        let context = ModelContext(AnkerStoreHolder.shared.store.container)
        context.autosaveEnabled = false
        let descriptor = FetchDescriptor<Week>(predicate: #Predicate { $0.isoYear == year && $0.isoWeek == week })
        let weeks: [Week]
        do {
            weeks = try context.fetch(descriptor)
        } catch {
            throw CaptureFailure.saveFailed
        }
        guard let task = TaskActions.create(title: input.title, target: target, weeks: weeks, save: false, modelContext: context),
              context.saveChanges() else {
            throw CaptureFailure.saveFailed
        }

        let title = task.title
        if AnkerCalendar.isSameDay(target.date, now) {
            return .result(dialog: "„\(title)“ ist für heute eingetragen.")
        }
        if let tomorrow = AnkerCalendar.iso.date(byAdding: .day, value: 1, to: now),
           AnkerCalendar.isSameDay(target.date, tomorrow) {
            return .result(dialog: "„\(title)“ ist für morgen eingetragen.")
        }
        let date = AnkerDateFormat.dayMonthYear(target.date)
        return .result(dialog: "„\(title)“ ist für den \(date) eingetragen.")
    }

    private enum CaptureFailure: LocalizedError {
        case setupRequired
        case saveFailed

        var errorDescription: String? {
            switch self {
            case .setupRequired:
                String(localized: "Öffne Anchorit und wähle zuerst, ob deine Aufgaben über iCloud synchronisiert werden sollen.")
            case .saveFailed:
                String(localized: "Die Aufgabe konnte nicht gespeichert werden.")
            }
        }
    }
}

struct AnchoritShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TaskCaptureIntent(),
            phrases: [
                "Neue Aufgabe in \(.applicationName)",
                "Aufgabe in \(.applicationName) erfassen"
            ],
            shortTitle: "Aufgabe erfassen",
            systemImageName: "plus"
        )
    }
}
