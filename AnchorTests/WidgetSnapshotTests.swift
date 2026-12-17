import SwiftData
import XCTest
@testable import Anchorit

/// Das Abbild für das Widget: die Anker der laufenden Woche, gerechnet aus dem Bestand, ohne
/// etwas anzulegen.
@MainActor
final class WidgetSnapshotTests: XCTestCase {
    /// Donnerstag, 26.11.2026 (KW 48).
    private let thursday = AnkerCalendar.date(year: 2026, month: 11, day: 26)

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(AnkerSchema.models)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    func testSnapshotListsAnchorsWithProgressAndTodaysOpenTasks() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = TaskActions.ensureWeek(containing: thursday, weeks: [], modelContext: context)
        let first = try XCTUnwrap(GoalActions.create(title: "Präsentation am Donnerstag", in: week, modelContext: context))
        _ = try XCTUnwrap(GoalActions.create(title: "Wieder laufen gehen", in: week, modelContext: context))

        let today = TaskActions.ensureDay(containing: thursday, in: week)
        let done = try XCTUnwrap(TaskActions.create(title: "Folien", priority: .b, on: today, linkedGoal: first, modelContext: context))
        done.isDone = true
        _ = try XCTUnwrap(TaskActions.create(title: "Probelauf mit dem Team", priority: .b, on: today, linkedGoal: first, modelContext: context))
        context.saveChanges()

        let snapshot = WidgetSnapshotCenter.snapshot(weeks: [week], now: thursday)

        XCTAssertEqual(snapshot.isoWeek, 48)
        XCTAssertEqual(snapshot.anchors.map(\.number), [1, 2])
        XCTAssertEqual(snapshot.anchors.map(\.title), ["Präsentation am Donnerstag", "Wieder laufen gehen"])
        XCTAssertEqual(snapshot.anchors[0].done, 1)
        XCTAssertEqual(snapshot.anchors[0].total, 2)
        XCTAssertEqual(snapshot.anchors[1].total, 0)
        XCTAssertEqual(snapshot.todayOpen, 1)
        XCTAssertEqual(snapshot.todayTotal, 2)
        XCTAssertTrue(snapshot.isCurrent(at: thursday))
    }

    /// Ohne gespeicherte Woche: ein leeres Abbild, und es entsteht keine Woche.
    func testSnapshotWithoutWeekCreatesNothing() throws {
        let container = try makeContainer()
        let context = container.mainContext

        let snapshot = WidgetSnapshotCenter.snapshot(weeks: [], now: thursday)

        XCTAssertTrue(snapshot.anchors.isEmpty)
        XCTAssertEqual(snapshot.todayOpen, 0)
        XCTAssertEqual(snapshot.todayTotal, 0)
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Week>()), 0)
    }

    /// Ein Abbild einer älteren App ohne `todayTotal` lässt sich weiter lesen.
    func testSnapshotWithoutTodayTotalStillDecodes() throws {
        let snapshot = WidgetSnapshotCenter.snapshot(weeks: [], now: thursday)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object.removeValue(forKey: "todayTotal")
        let decoded = try JSONDecoder().decode(AnchorWidgetSnapshot.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(decoded.todayTotal)
        XCTAssertEqual(decoded.todayOpen, 0)
    }

    /// Eine Woche später gilt das Abbild nicht mehr — das Widget zeigt dann „Neue Woche".
    func testSnapshotExpiresWithItsWeek() {
        let snapshot = WidgetSnapshotCenter.snapshot(weeks: [], now: thursday)
        let nextMonday = AnkerCalendar.date(year: 2026, month: 11, day: 30)
        XCTAssertTrue(snapshot.isCurrent(at: AnkerCalendar.date(year: 2026, month: 11, day: 29)))
        XCTAssertFalse(snapshot.isCurrent(at: nextMonday))
    }

    func testSnapshotRoundTripsThroughJSON() throws {
        let snapshot = WidgetSnapshotCenter.snapshot(weeks: [], now: thursday)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        try snapshot.write(to: url)
        XCTAssertEqual(AnchorWidgetSnapshot.load(from: url), snapshot)
    }
}
