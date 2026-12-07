import SwiftData
import XCTest
@testable import Anchorit

@MainActor
final class TaskEditorAnchorSelectionTests: XCTestCase {
    func testRenamingKeepsAnchorOnAnotherCopyOfTheSameWeek() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let dayWeek = makeWeek(in: context)
        let anchorWeek = makeWeek(in: context)
        let goal = makeGoal(in: context, week: anchorWeek)
        let task = try makeTask(in: context, week: dayWeek, goal: goal)
        let originalGoalID = task.linkedGoal?.id

        XCTAssertFalse(dayWeek.goalList.contains { $0.id == goal.id })
        XCTAssertTrue(TaskActions.rename(task, to: "Neuer Titel", modelContext: context))
        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: originalGoalID, originalGoalID: originalGoalID,
            targetWeek: dayWeek, modelContext: context
        )

        XCTAssertFalse(changed)
        XCTAssertEqual(task.title, "Neuer Titel")
        XCTAssertEqual(task.linkedGoal?.id, goal.id)
    }

    func testRenamingKeepsAnchorWhileItsWeekIsMissing() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = makeWeek(in: context)
        let goal = makeGoal(in: context, week: nil)
        let task = try makeTask(in: context, week: week, goal: goal)
        let originalGoalID = task.linkedGoal?.id

        XCTAssertNil(goal.week)
        XCTAssertTrue(TaskActions.rename(task, to: "Neuer Titel", modelContext: context))
        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: originalGoalID, originalGoalID: originalGoalID,
            targetWeek: week, modelContext: context
        )

        XCTAssertFalse(changed)
        XCTAssertEqual(task.linkedGoal?.id, goal.id)
    }

    func testRenamingKeepsAnExistingFifthAnchor() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = makeWeek(in: context)
        let goals = (0..<5).map { makeGoal(in: context, week: week, order: $0) }
        let goal = goals[4]
        let task = try makeTask(in: context, week: week, goal: goal)
        let originalGoalID = task.linkedGoal?.id

        XCTAssertFalse(GoalOrdering.anchors(in: week).contains { $0.id == goal.id })
        XCTAssertTrue(TaskActions.rename(task, to: "Neuer Titel", modelContext: context))
        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: originalGoalID, originalGoalID: originalGoalID,
            targetWeek: week, modelContext: context
        )

        XCTAssertFalse(changed)
        XCTAssertEqual(task.linkedGoal?.id, goal.id)
    }

    func testUnchangedEmptyDraftPreservesAnAnchorReceivedWhileEditing() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = makeWeek(in: context)
        let goal = makeGoal(in: context, week: week)
        let task = try makeTask(in: context, week: week, goal: nil)
        let originalGoalID = task.linkedGoal?.id

        // Der Editor wurde ohne Anker geöffnet; anschließend kommt eine Zuordnung an.
        TaskActions.link(task, to: goal, modelContext: context)
        XCTAssertTrue(TaskActions.rename(task, to: "Neuer Titel", modelContext: context))
        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: nil, originalGoalID: originalGoalID,
            targetWeek: week, modelContext: context
        )

        XCTAssertFalse(changed)
        XCTAssertEqual(task.linkedGoal?.id, goal.id)
    }

    func testUnchangedDraftPreservesAChangedAnchorReceivedWhileEditing() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = makeWeek(in: context)
        let original = makeGoal(in: context, week: week)
        let received = makeGoal(in: context, week: week, order: 1)
        let task = try makeTask(in: context, week: week, goal: original)

        TaskActions.link(task, to: received, modelContext: context)
        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: original.id, originalGoalID: original.id,
            targetWeek: week, modelContext: context
        )

        XCTAssertFalse(changed)
        XCTAssertEqual(task.linkedGoal?.id, received.id)
    }

    func testExplicitNoAnchorClearsTheSelection() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = makeWeek(in: context)
        let goal = makeGoal(in: context, week: week)
        let task = try makeTask(in: context, week: week, goal: goal)

        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: nil, originalGoalID: goal.id,
            targetWeek: week, modelContext: context
        )

        XCTAssertTrue(changed)
        XCTAssertNil(task.linkedGoal)
    }

    func testChangedSelectionResolvesAnAnchorOnAnotherCopyOfTheSameWeek() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let dayWeek = makeWeek(in: context)
        let anchorWeek = makeWeek(in: context)
        let goal = makeGoal(in: context, week: anchorWeek)
        let task = try makeTask(in: context, week: dayWeek, goal: nil)

        XCTAssertFalse(dayWeek.goalList.contains { $0.id == goal.id })
        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: goal.id, originalGoalID: nil,
            targetWeek: dayWeek, modelContext: context
        )

        XCTAssertTrue(changed)
        XCTAssertEqual(task.linkedGoal?.id, goal.id)
    }

    func testUnknownSelectedAnchorDoesNotClearTheCurrentSelection() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = makeWeek(in: context)
        let goal = makeGoal(in: context, week: week)
        let task = try makeTask(in: context, week: week, goal: goal)

        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: UUID(), originalGoalID: goal.id,
            targetWeek: week, modelContext: context
        )

        XCTAssertFalse(changed)
        XCTAssertEqual(task.linkedGoal?.id, goal.id)
    }

    func testAnchorFromAnotherWeekDoesNotReplaceTheCurrentSelection() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = makeWeek(in: context)
        let later = makeWeek(in: context, offset: 1)
        let goal = makeGoal(in: context, week: week)
        let other = makeGoal(in: context, week: later)
        let task = try makeTask(in: context, week: week, goal: goal)

        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: other.id, originalGoalID: goal.id,
            targetWeek: week, modelContext: context
        )

        XCTAssertFalse(changed)
        XCTAssertEqual(task.linkedGoal?.id, goal.id)
    }

    func testWeekChangeDoesNotRestoreTheOriginalAnchor() throws {
        let container = try makeContainer()
        let context = container.mainContext
        let week = makeWeek(in: context)
        let later = makeWeek(in: context, offset: 1)
        let goal = makeGoal(in: context, week: week)
        let task = try makeTask(in: context, week: week, goal: goal)

        TaskActions.move(task, to: later.nominalMonday, weeks: [week, later], modelContext: context)
        XCTAssertNil(task.linkedGoal)
        let changed = TaskActions.updateAnchorSelection(
            task, selectedGoalID: goal.id, originalGoalID: goal.id,
            targetWeek: later, modelContext: context
        )

        XCTAssertFalse(changed)
        XCTAssertNil(task.linkedGoal)
        XCTAssertEqual(task.day?.week?.id, later.id)
    }

    private func makeContainer() throws -> ModelContainer {
        let schema = Schema(AnkerSchema.models)
        let configuration = ModelConfiguration(
            schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    private func makeWeek(in context: ModelContext, offset: Int = 0) -> Week {
        let date = AnkerCalendar.date(year: 2026, month: 8, day: 3 + offset * 7)
        let interval = AnkerCalendar.weekInterval(containing: date)
        let week = Week(
            isoYear: interval.isoYear, isoWeek: interval.isoWeek,
            monday: interval.monday, sunday: interval.sunday
        )
        context.insert(week)
        return week
    }

    private func makeGoal(in context: ModelContext, week: Week?, order: Int = 0) -> Goal {
        let goal = Goal(title: "Anker \(order + 1)", colorHex: "#000000", order: order, week: week)
        context.insert(goal)
        if let week, !week.goalList.contains(where: { $0.id == goal.id }) {
            week.appendGoal(goal)
        }
        return goal
    }

    private func makeTask(in context: ModelContext, week: Week, goal: Goal?) throws -> AnkerTask {
        let day = TaskActions.ensureDay(containing: week.nominalMonday, in: week)
        return try XCTUnwrap(TaskActions.create(
            title: "Aufgabe", priority: .b, on: day, linkedGoal: goal, modelContext: context
        ))
    }
}
