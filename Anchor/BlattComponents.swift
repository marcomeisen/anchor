import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Kopf eines Bildschirms

/// Kleine Zeile oben, große Zeile darunter — „KW 48 · noch 6 Tage" über „Montag, 23.".
///
/// Literale am Aufrufort werden übersetzt (`LocalizedStringKey`); eine `String`-Variable wird
/// wörtlich gesetzt — sie muss schon übersetzt sein (`String(localized:)`). Wie bei `Text`
/// ist die `String`-Variante absichtlich nachrangig, sonst träfe ein Literal sie zuerst.
struct BlattHeading: View {
    private let eyebrow: Text
    private let title: Text
    var eyebrowColor: Color = AnkerColor.inkSecond
    var titleStyle: AnkerTextStyle = AnkerType.title2

    init(
        eyebrow: LocalizedStringKey,
        title: LocalizedStringKey,
        eyebrowColor: Color = AnkerColor.inkSecond,
        titleStyle: AnkerTextStyle = AnkerType.title2
    ) {
        self.eyebrow = Text(eyebrow)
        self.title = Text(title)
        self.eyebrowColor = eyebrowColor
        self.titleStyle = titleStyle
    }

    @_disfavoredOverload
    init<Eyebrow: StringProtocol, Title: StringProtocol>(
        eyebrow: Eyebrow,
        title: Title,
        eyebrowColor: Color = AnkerColor.inkSecond,
        titleStyle: AnkerTextStyle = AnkerType.title2
    ) {
        self.eyebrow = Text(verbatim: String(eyebrow))
        self.title = Text(verbatim: String(title))
        self.eyebrowColor = eyebrowColor
        self.titleStyle = titleStyle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AnkerSpacing.s0) {
            eyebrow
                .ankerType(AnkerType.overline)
                .foregroundStyle(eyebrowColor)
            title
                .ankerType(titleStyle)
                .foregroundStyle(AnkerColor.ink)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Eine Abschnittsbeschriftung mit optionaler Zahl rechts.
/// `title` wie bei `BlattHeading`: ein Literal wird übersetzt, eine `String`-Variable nicht.
/// `trailing` ist meist eine Zahl und bleibt wörtlich.
struct BlattSectionLabel: View {
    private let title: Text
    var trailing: String?

    init(title: LocalizedStringKey, trailing: String? = nil) {
        self.title = Text(title)
        self.trailing = trailing
    }

    @_disfavoredOverload
    init<Title: StringProtocol>(title: Title, trailing: String? = nil) {
        self.title = Text(verbatim: String(title))
        self.trailing = trailing
    }

    var body: some View {
        HStack {
            title
            Spacer()
            if let trailing {
                Text(verbatim: trailing).monospacedDigit()
            }
        }
        .ankerType(AnkerType.overline)
        .foregroundStyle(AnkerColor.inkSecond)
        .padding(.horizontal, AnkerSpacing.s1)
    }
}

// MARK: - Die vier Anker als Leiste

/// Vier gut lesbare Anker: auf dem iPhone zwei Spalten, bei großer Schrift eine.
/// Eine Fortschrittsangabe genügt; die Punkte bleiben in den Detailansichten.
struct BlattAnchorStrip: View {
    let sheet: WeekSheet
    var onSelect: (Goal) -> Void
    var onAddAnchor: (() -> Void)?

#if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
#endif

    private var columns: [GridItem] {
        let count: Int
#if os(iOS)
        if dynamicTypeSize.isAccessibilitySize {
            count = 1
        } else if horizontalSizeClass == .compact {
            count = 2
        } else {
            count = min(4, max(1, sheet.anchorLanes.count + (onAddAnchor == nil ? 0 : 1)))
        }
#else
        count = min(4, max(1, sheet.anchorLanes.count + (onAddAnchor == nil ? 0 : 1)))
#endif
        return Array(repeating: GridItem(.flexible(), spacing: AnkerSpacing.s3, alignment: .top), count: count)
    }

    private var titleLineLimit: Int? {
#if os(iOS)
        dynamicTypeSize.isAccessibilitySize ? nil : 2
#else
        2
#endif
    }

    var body: some View {
        let lanes = sheet.anchorLanes
        LazyVGrid(columns: columns, alignment: .leading, spacing: AnkerSpacing.s3) {
            ForEach(lanes) { lane in
                if let goal = lane.goal {
                    Button { onSelect(goal) } label: { cell(lane) }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Anker \(lane.numberLabel), \(lane.title), \(lane.doneCount) von \(lane.tasks.count) erledigt")
                        .accessibilityIdentifier("anchorCell.\(lane.numberLabel)")
                }
            }
            if lanes.count < 4, let onAddAnchor {
                Button(action: onAddAnchor) {
                    VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                        Text(verbatim: "\(lanes.count + 1)")
                            .ankerType(AnkerType.anchorNumber)
                            .foregroundStyle(AnkerColor.inkTertiary)
                        Text("Anker setzen")
                            .ankerType(AnkerType.label)
                            .foregroundStyle(AnkerColor.inkSecond)
                    }
                    .padding(AnkerSpacing.s3)
                    .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
                    .ankerCard(fill: AnkerColor.surface)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Deine Anker")
    }

    private func cell(_ lane: WeekSheet.Lane) -> some View {
        VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
            HStack(alignment: .firstTextBaseline, spacing: AnkerSpacing.s2) {
                Text(verbatim: lane.numberLabel)
                    .ankerType(AnkerType.anchorNumber)
                Text(verbatim: lane.title)
                    .ankerType(AnkerType.anchorTitle)
                    .lineLimit(titleLineLimit)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("\(lane.doneCount) von \(lane.tasks.count) erledigt")
                .ankerType(AnkerType.meta)
                .monospacedDigit()
                .foregroundStyle(AnkerColor.inkSecond)
        }
        .foregroundStyle(AnkerColor.ink)
        .padding(AnkerSpacing.s3)
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .ankerCard()
        .contentShape(Rectangle())
    }
}

// MARK: - Aufgabe als Chip

/// Eine Aufgabe im Wochenraster: Ankernummer und Titel, erledigt durchgestrichen.
///
/// Antippen ändert **nichts** — das Kästchen hakt ab, die Zeile nicht. Alles Weitere steht im
/// Kontextmenü; auf dem Mac lässt sich der Chip ziehen.
struct TaskChip: View {
    @Environment(\.modelContext) private var modelContext
    let task: AnkerTask
    var number: String?
    var compact = false
    var showsCheckbox = false
    /// Antippen wählt die Aufgabe zum Einplanen aus (iPhone, Woche nach Tag). Es ändert
    /// keinen Zustand an der Aufgabe — erst „Hierher" bei einem Tag tut das.
    var onPick: (() -> Void)?
    var isPicked = false
    var onUndoableAction: ((TaskUndoNotice) -> Void)?

    @State private var showingMove = false
    @State private var showingEditor = false
    @State private var isHovering = false

    var body: some View {
        chip
            .sheet(isPresented: $showingMove) {
                TaskMoveSheet(tasks: [task]) { snapshots in
                    onUndoableAction?(TaskUndoNotice(message: "Aufgabe verschoben", snapshots: snapshots))
                }
                .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingEditor) {
                TaskEditorSheet(task: task, onUndoableAction: onUndoableAction)
                    .presentationDetents([.medium, .large])
            }
    }

    /// Die Anker der Woche, zu der die Aufgabe gehört — über den Tag, sonst über den Anker.
    private var anchors: [Goal] {
        guard let week = task.day?.week ?? task.linkedGoal?.week else { return [] }
        return GoalOrdering.anchors(in: week)
    }

    @ViewBuilder
    private var chipMarks: some View {
        if showsCheckbox {
            Button(action: toggle) {
                TaskCheckmark(isDone: task.isDone, size: 16)
                    .ankerTapTarget(16)
            }
            .buttonStyle(.plain)
        }
        if let number {
            Text(verbatim: number)
                .ankerType(AnkerType.numericSmall)
                .monospacedDigit()
                .foregroundStyle(task.isDone ? AnkerColor.inkTertiary : AnkerColor.inkSecond)
        }
    }

    private func chipTitle(lines: Int) -> some View {
        Text(verbatim: task.title)
            .ankerType(AnkerType.taskChip)
            .foregroundStyle(task.isDone ? AnkerColor.inkTertiary : AnkerColor.ink)
            .strikethrough(task.isDone, color: AnkerColor.inkTertiary)
            .lineLimit(lines)
            .multilineTextAlignment(.leading)
    }

    /// Klein und in Tinte hinter dem Titel; die Beschriftung trägt `accessibilityText`.
    @ViewBuilder
    private var recurrenceMark: some View {
        if let rule = task.recurrence {
            TaskRecurrenceMark(rule: rule)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var chipContent: some View {
        if compact {
#if os(macOS)
            // Ein Umbruch verändert nur den Titel, nicht die Position des Kästchens.
            // Das Wochenraster sichert die nötige Textbreite durch seine Mindestspalten.
            HStack(alignment: .top, spacing: AnkerSpacing.s1h) {
                VStack(alignment: .leading, spacing: AnkerSpacing.s1) {
                    chipMarks
                    recurrenceMark
                }
                .fixedSize(horizontal: true, vertical: false)
                .padding(.top, AnkerSpacing.s0)
                chipTitle(lines: 2)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
#else
            // In schmalen Spalten bekommt ein längerer Titel die volle Breite, statt
            // zwischen Kästchen und Rand bis auf einzelne Buchstaben zusammengedrückt zu werden.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AnkerSpacing.s2) {
                    chipMarks
                    chipTitle(lines: 1).fixedSize()
                    recurrenceMark
                }
                VStack(alignment: .leading, spacing: AnkerSpacing.s1) {
                    HStack(spacing: AnkerSpacing.s2) {
                        chipMarks
                        recurrenceMark
                    }
                    chipTitle(lines: 3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
#endif
        } else {
            HStack(spacing: AnkerSpacing.s1 + 2) {
                chipMarks
                chipTitle(lines: 2)
                recurrenceMark
            }
        }
    }

    private var horizontalPadding: CGFloat {
#if os(macOS)
        compact ? AnkerSpacing.s1 : AnkerSpacing.s2
#else
        AnkerSpacing.s2
#endif
    }

    private var chip: some View {
        chipContent
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, AnkerSpacing.s1h)
        .frame(maxWidth: compact ? .infinity : nil, alignment: .leading)
        .background(
            chipFill,
            in: RoundedRectangle(cornerRadius: AnkerRadius.chip, style: .continuous)
        )
        .overlay {
            if isPicked {
                RoundedRectangle(cornerRadius: AnkerRadius.chip, style: .continuous)
                    .strokeBorder(AnkerColor.accentMark, lineWidth: AnkerBorder.focus)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: AnkerRadius.chip, style: .continuous))
        .onTapGesture { onPick?() }
        .draggable(task.id.uuidString) {
            Text(verbatim: task.title)
                .ankerType(AnkerType.meta)
                .padding(AnkerSpacing.s2)
                .background(AnkerColor.card, in: RoundedRectangle(cornerRadius: AnkerRadius.chip, style: .continuous))
        }
        .contextMenu { menu }
#if os(macOS)
        .onHover { isHovering = $0 }
        .help(task.title)
#endif
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("taskChip")
        .accessibilityAction(named: task.isDone ? Text("Als offen markieren") : Text("Als erledigt markieren"), toggle)
        .accessibilityAction(named: "Aufgabe bearbeiten") { showingEditor = true }
        .accessibilityActions {
            ForEach(Array(anchors.enumerated()), id: \.element.id) { index, goal in
                Button("Anker \(index + 1): \(goal.title)") { link(goal) }
            }
        }
        .accessibilityAction(named: "Ohne Tag") { unschedule() }
        .accessibilityAction(named: "Verschieben") { showingMove = true }
        .accessibilityAction(named: "Ohne Anker") { link(nil) }
        .accessibilityAction(named: "In die nächste Woche") { moveToNextWeek() }
        .accessibilityAction(named: "Aufgabe löschen") { delete() }
        .accessibilityActions {
            TaskRecurrenceAccessibilityActions(task: task, perform: setRecurrence)
        }
    }

    private var chipFill: Color {
        if isPicked { return AnkerColor.accentTint }
#if os(macOS)
        if compact { return isHovering ? AnkerColor.surface : .clear }
#endif
        return task.isDone ? .clear : AnkerColor.surface
    }

    private var accessibilityText: String {
        // Aus dem Anker selbst, nicht aus `number`: das Raster zeigt die Nummer nicht an (die Zeile
        // ist der Anker) und übergibt keine — VoiceOver las dort jede Aufgabe als „Ohne Anker".
        let anchor: String
        if let goal = task.linkedGoal {
            if let week = goal.week, let anchorNumber = GoalOrdering.anchorNumber(of: goal, in: week) {
                anchor = String(localized: "Anker \(anchorNumber)")
            } else {
                anchor = goal.title
            }
        } else {
            anchor = String(localized: "Ohne Anker")
        }
        let base = task.isDone
            ? String(localized: "\(task.title), \(anchor), erledigt")
            : "\(task.title), \(anchor)"
        guard let rule = task.recurrence else { return base }
        return "\(base), \(rule.accessibilityDescription)"
    }

    @ViewBuilder
    private var menu: some View {
        Button(task.isDone ? "Als offen markieren" : "Als erledigt markieren", action: toggle)
        Button("Bearbeiten …") { showingEditor = true }
        Menu("Anker") {
            ForEach(Array(anchors.enumerated()), id: \.element.id) { index, goal in
                Button {
                    link(goal)
                } label: {
                    Label(verbatim: "\(index + 1) · \(goal.title)", ankerIcon: task.linkedGoal?.id == goal.id ? .check : .goal)
                }
            }
            if !anchors.isEmpty {
                Divider()
            }
            Button {
                link(nil)
            } label: {
                Label("Ohne Anker", ankerIcon: task.linkedGoal == nil ? .check : .clear)
            }
        }
        TaskRecurrenceMenu(current: task.recurrence, perform: setRecurrence)
        Button("Verschieben …") { showingMove = true }
        Button("In die nächste Woche", action: moveToNextWeek)
        if task.day != nil {
            Button("Ohne Tag", action: unschedule)
        }
        Divider()
        Button("Aufgabe löschen", role: .destructive, action: delete)
    }

    /// Derselbe Wochentag eine Woche später — ohne Tag der Montag der Folgewoche. Gerechnet ab der
    /// Woche der Aufgabe (Tag, sonst Anker), nicht ab heute: im Raster einer späteren Woche ging
    /// „nächste Woche" sonst rückwärts.
    private func moveToNextWeek() {
        let snapshot = TaskActions.snapshot(task)
        let base = task.day.map { AnkerCalendar.nominalDate(of: $0) }
            ?? task.linkedGoal?.week?.nominalMonday
            ?? Date()
        let monday = AnkerCalendar.weekInterval(containing: base).monday
        guard let next = AnkerCalendar.iso.date(byAdding: .weekOfYear, value: 1, to: monday) else { return }
        TaskActions.move(task, toWeekStarting: next, weeks: [], modelContext: modelContext)
        onUndoableAction?(TaskUndoNotice(message: "In die nächste Woche verschoben", snapshots: [snapshot]))
    }

    private func toggle() {
        let snapshot = TaskActions.snapshot(task)
        let next = TaskActions.toggleDone(task, modelContext: modelContext)
        if let message = TaskRecurrenceText.spawnedMessage(for: next) {
            onUndoableAction?(TaskUndoNotice(message: message, snapshots: [snapshot]))
        } else if task.isDone {
            onUndoableAction?(TaskUndoNotice(message: "Erledigt", snapshots: [snapshot]))
        } else {
            onUndoableAction?(TaskUndoNotice(message: "Wieder offen", snapshots: [snapshot]))
        }
    }

    private func setRecurrence(_ rule: TaskRecurrence?) {
        let snapshot = TaskActions.snapshot(task)
        guard TaskActions.setRecurrence(task, to: rule, modelContext: modelContext) else { return }
        if rule == nil {
            onUndoableAction?(TaskUndoNotice(message: "Wiederholung beendet", snapshots: [snapshot]))
        } else {
            onUndoableAction?(TaskUndoNotice(message: "Wiederholung gesetzt", snapshots: [snapshot]))
        }
    }

    private func unschedule() {
        let snapshot = TaskActions.snapshot(task)
        TaskActions.unschedule(task, modelContext: modelContext)
        onUndoableAction?(TaskUndoNotice(message: "Ohne Tag", snapshots: [snapshot]))
    }

    private func delete() {
        let snapshot = TaskActions.snapshot(task)
        TaskActions.delete(task, modelContext: modelContext)
        onUndoableAction?(TaskUndoNotice(message: "Aufgabe gelöscht", snapshots: [snapshot]))
    }

    private func link(_ goal: Goal?) {
        guard task.linkedGoal?.id != goal?.id else { return }
        let snapshot = TaskActions.snapshot(task)
        TaskActions.link(task, to: goal, modelContext: modelContext)
        onUndoableAction?(TaskUndoNotice(message: goal == nil ? "Anker gelöst" : "Anker gesetzt", snapshots: [snapshot]))
    }
}

// MARK: - Ablegen

enum BlattDrop {
    /// Legt die gezogene Aufgabe auf Tag und Anker — `date == nil` heißt „ohne Tag".
    ///
    /// Vor dem Ändern entsteht ein Schnappschuss; `onUndoable` bekommt den Rückgängig-Hinweis
    /// (zum Beispiel `undo.present`). Ein Drop, der nichts ändert, meldet keinen.
    @MainActor
    @discardableResult
    static func place(
        _ payload: [String],
        on date: Date?,
        goal: Goal?,
        weeks: [Week],
        modelContext: ModelContext,
        onUndoable: (TaskUndoNotice) -> Void = { _ in }
    ) -> Bool {
        guard let raw = payload.first, let id = UUID(uuidString: raw) else { return false }
        let descriptor = FetchDescriptor<AnkerTask>(predicate: #Predicate { $0.id == id })
        guard let task = try? modelContext.fetch(descriptor).first else { return false }
        // Die Ursprungszeile einer `TaskCard` wartet auf das Drag-Ende, sonst bleibt sie blass.
        defer { TaskDragEvents.end(taskID: id) }

        let snapshot = TaskActions.snapshot(task)
        if let date {
            TaskActions.place(task, on: date, goalID: goal?.id, weeks: weeks, modelContext: modelContext)
        } else {
            TaskActions.unschedule(task, modelContext: modelContext)
            TaskActions.link(task, to: goal, modelContext: modelContext)
        }

        let after = TaskActions.snapshot(task)
        if after.dayID != snapshot.dayID || after.goalID != snapshot.goalID {
            onUndoable(TaskUndoNotice(message: "Aufgabe verschoben", snapshots: [snapshot]))
        }
        return true
    }
}

// MARK: - Rückgängig

struct BlattUndoBar: View {
    @ObservedObject var coordinator: TaskUndoCoordinator
    let weeks: [Week]
    @Environment(\.modelContext) private var modelContext
    @ObservedObject private var shortcutOwner = UndoShortcutOwner.shared

    private var ownsShortcut: Bool {
        shortcutOwner.owner == ObjectIdentifier(coordinator)
    }

    /// ⌘Z beim Tippen gehört dem Textfeld: das Tastenkürzel eines Knopfs kommt vor dem
    /// Bearbeiten-Menü an und nahm dem Feld sein eigenes Undo.
    private func performUndo() {
#if os(macOS)
        if NSApp.keyWindow?.firstResponder is NSText {
            NSApp.sendAction(Selector(("undo:")), to: nil, from: nil)
            return
        }
#endif
        coordinator.undo(weeks: weeks, modelContext: modelContext)
    }

    var body: some View {
        if let notice = coordinator.notice {
            HStack {
                Text(verbatim: notice.message)
                    .ankerType(AnkerType.label)
                    .foregroundStyle(AnkerColor.onInk)
                Spacer()
                Button("Rückgängig") {
                    coordinator.undo(weeks: weeks, modelContext: modelContext)
                }
                .ankerType(AnkerType.label)
                .foregroundStyle(AnkerColor.onInk)
                .buttonStyle(.plain)
                .background {
                    // Das Kürzel an einem unsichtbaren zweiten Knopf: der sichtbare macht immer das
                    // Undo der Leiste, das Kürzel achtet auf ein tippendes Textfeld.
                    if ownsShortcut {
                        Button("Rückgängig", action: performUndo)
                            .keyboardShortcut("z", modifiers: .command)
                            .opacity(0)
                            .accessibilityHidden(true)
                    }
                }
            }
            .padding(.horizontal, AnkerSpacing.s4)
            .frame(minHeight: 48)
            .background(AnkerColor.ink, in: RoundedRectangle(cornerRadius: AnkerRadius.bar, style: .continuous))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - Leerer Zustand

/// `text` wie bei `BlattHeading`: ein Literal wird übersetzt, eine `String`-Variable nicht.
struct BlattEmptyNote: View {
    private let text: Text

    init(text: LocalizedStringKey) {
        self.text = Text(text)
    }

    @_disfavoredOverload
    init<Content: StringProtocol>(text: Content) {
        self.text = Text(verbatim: String(text))
    }

    var body: some View {
        text
            .ankerType(AnkerType.body)
            .foregroundStyle(AnkerColor.inkSecond)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(AnkerSpacing.s4)
            .ankerCard(fill: AnkerColor.surface, elevated: false)
    }
}

// MARK: - Datum

enum BlattDates {
    /// Zweistellig in beiden Sprachen, damit die schmalen Spaltenköpfe gleich breit bleiben.
    /// Die Systemabkürzungen wären im Englischen dreistellig („Mon").
    static var weekdayNames: [String] {
        AppLanguage.isGermanActive
            ? ["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"]
            : ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
    }

    static func isToday(_ date: Date, now: Date = Date()) -> Bool {
        AnkerCalendar.isSameDay(date, now)
    }

    static func remainingDays(in sheet: WeekSheet, now: Date = Date()) -> Int? {
        guard let index = sheet.dates.firstIndex(where: { isToday($0, now: now) }) else { return nil }
        return 6 - index
    }
}

/// Der kleine Rückgängig-Hinweis mit Ablaufbalken — für Ansichten außerhalb von „Blatt“
/// (Tagesdetail).
struct TaskUndoToast: View {
    let notice: TaskUndoNotice
    let onUndo: () -> Void

    @State private var progress: CGFloat = 1

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: AnkerSpacing.s3) {
                Text(notice.message)
                    .ankerType(AnkerType.caption)
                    .foregroundStyle(AnkerColor.ink)
                    .lineLimit(1)
                Spacer(minLength: AnkerSpacing.s2)
                Button("Rückgängig", action: onUndo)
                    .ankerType(AnkerType.caption)
                    .foregroundStyle(AnkerColor.accentInk)
                    .buttonStyle(.plain)
            }
            .padding(.horizontal, AnkerSpacing.s4)
            .padding(.vertical, AnkerSpacing.s3)

            AnkerProgressBar(
                progress: progress,
                tint: AnkerColor.accentMark,
                track: .clear,
                thickness: AnkerBorder.rule
            )
        }
        // Der Ablaufbalken sitzt buendig an der Unterkante. Ohne Beschnitt stuenden seine
        // scharfen Enden ueber die runde Karte hinaus.
        .clipShape(RoundedRectangle(cornerRadius: AnkerRadius.card, style: .continuous))
        .ankerCard()
        .onAppear {
            progress = 1
            withAnimation(.linear(duration: 4)) {
                progress = 0
            }
        }
        .id(notice.id)
        .accessibilityElement(children: .combine)
    }
}

/// Ein Symbolknopf im Fensterkopf — auf allen Plattformen (der iPhone-Baustein
/// `AnkerHeaderButton` existiert nur unter iOS).
struct BlattIconButton: View {
    let icon: AnkerIcon
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(icon)
                .ankerIcon(AnkerIconSize.m)
                .foregroundStyle(AnkerColor.ink)
                .frame(width: 40, height: 40)
                .ankerTapTarget(40)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(Text(label))
    }
}

/// Der Weg zurück aus einer Detailansicht auf Mac und iPad.
///
/// Über `dismiss` aus der Umgebung, **nicht** über eine hereingereichte Closure: der Baustein
/// von `navigationDestination` ist escapend und hält eine Momentaufnahme der Wurzelansicht —
/// ein Zurück darüber schriebe in eine Kopie.
struct BlattBackBar: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                HStack(spacing: AnkerSpacing.s1) {
                    Image(.chevronLeft).ankerIcon(AnkerIconSize.s)
                    Text("Zurück")
                }
                .ankerType(AnkerType.label)
                .foregroundStyle(AnkerColor.ink)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut("[", modifiers: .command)
            Spacer()
        }
        .padding(.horizontal, AnkerSpacing.screenPadding)
        .background(AnkerColor.ground)
    }
}
