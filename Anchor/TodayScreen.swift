import SwiftData
import SwiftUI

/// Heute zeigt zuerst die Anker und die geplanten Aufgaben. Offenes aus früheren Tagen bleibt
/// als Vorschau erreichbar. Beim Auswählen wird der vollständige Bestand sichtbar, damit
/// eine Sammelaktion immer auf Aufgaben angewendet wird, die in dieser Ansicht zu sehen sind.
struct TodayScreen: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Week.monday) private var weeks: [Week]
    @Query(filter: #Predicate<AnkerTask> { $0.day == nil && $0.linkedGoal == nil }, sort: \AnkerTask.order)
    private var inbox: [AnkerTask]

    @StateObject private var undo = TaskUndoCoordinator()
    @StateObject private var selection = TaskSelectionModel()
    @State private var showsAllOverdue = false

    @AppStorage(AppSettingsKey.reminderOfferAnswered) private var reminderOfferAnswered = false
    @AppStorage(AppSettingsKey.reminderWeekStartEnabled) private var weekStartReminderOn = false
    @AppStorage(AppSettingsKey.reminderReviewEnabled) private var reviewReminderOn = false

    var now: Date = Date()
    var onOpenAnchor: (Goal) -> Void
    var onStartWeek: () -> Void
    var onOpenWeek: () -> Void
    /// Öffnet den Rückblick der Woche, die mit diesem Montag beginnt.
    var onReview: (Date) -> Void

    private var sheet: WeekSheet {
        WeekSheet(monday: AnkerCalendar.weekInterval(containing: now).monday, weeks: weeks, inbox: inbox)
    }

    var body: some View {
        let sheet = sheet
        let today = sheet.tasks(on: now).sorted { !$0.isDone && $1.isDone }
        // Unerledigtes von gestern verschwindet nicht bis zum Rückblick, es rückt hier nach.
        let overdue = sheet.overdueTasks(before: now)

        ScrollView {
            VStack(alignment: .leading, spacing: AnkerSpacing.s5) {
                BlattHeading(
                    eyebrow: AnkerDateFormat.weekdayLongWithDayMonth(now),
                    title: String(localized: "Heute"),
                    titleStyle: AnkerType.title1
                )

                if sheet.anchorLanes.isEmpty {
                    startWeekCard
                } else {
                    VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                        Text("Deine Anker")
                            .ankerType(AnkerType.subheadline)
                            .foregroundStyle(AnkerColor.ink)
                            .accessibilityAddTraits(.isHeader)
                        BlattAnchorStrip(sheet: sheet, onSelect: onOpenAnchor, onAddAnchor: onStartWeek)
                    }
                    if showsReminderOffer {
                        reminderOfferCard
                    }
                }

                VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: AnkerSpacing.s3) {
                            todaySectionTitle.fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: AnkerSpacing.s2)
                            todaySectionActions(today)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                            todaySectionTitle
                            todaySectionActions(today)
                        }
                    }
                    if today.isEmpty {
                        BlattEmptyNote(text: String(localized: "Für heute ist nichts geplant. Schreib unten, was ansteht — oder hol dir etwas aus der Woche."))
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(today.enumerated()), id: \.element.id) { index, task in
                                if index > 0 { AnkerRule(weight: .row) }
                                TaskCard(
                                    task: task,
                                    showPriority: false,
                                    metaLine: todayMetaLine,
                                    showsAnchorNumber: showsTodayAnchorNumber,
                                    isSelectionMode: selection.isActive,
                                    isSelected: selection.contains(task),
                                    onSelectionToggle: { selection.toggle(task) },
                                    onStartSelection: { withAnimation(feedbackAnimation) { selection.start(with: task) } },
                                    onUndoableAction: undo.present
                                )
                                .padding(.horizontal, AnkerSpacing.s3)
                            }
                        }
                        .ankerCard()
                    }
                }

                if let previous = unreviewedPreviousWeek {
                    reviewCard(
                        title: "Letzte Woche ist noch offen.",
                        detail: "\(AnkerDateFormat.calendarWeek(previous.isoWeek)) · pro Anker eine ehrliche Antwort.",
                        monday: previous.monday
                    )
                }

                if showsReviewPrompt(sheet) {
                    reviewCard(title: "Wie lief die Woche?", detail: "Pro Anker eine ehrliche Antwort.", monday: sheet.monday)
                }

                if !overdue.isEmpty {
                    overdueSection(overdue, showsSelectButton: today.isEmpty)
                }

                let unplanned = sheet.unplanned.count
                if unplanned > 0 {
                    Button(action: onOpenWeek) {
                        HStack {
                            Text("Noch ohne Tag")
                            Spacer()
                            Text(verbatim: "\(unplanned)")
                                .ankerType(AnkerType.numeric)
                                .foregroundStyle(AnkerColor.inkSecond)
                            Image(.chevronRight).ankerIcon(AnkerIconSize.xs)
                        }
                        .ankerType(AnkerType.label)
                        .foregroundStyle(AnkerColor.ink)
                        .padding(.horizontal, AnkerSpacing.s1)
                        .frame(minHeight: 48)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Noch ohne Tag")
                    .accessibilityValue(Text(verbatim: "\(unplanned)"))
                }
            }
            .padding(.horizontal, AnkerSpacing.screenPadding)
            .padding(.top, AnkerSpacing.s3)
            .padding(.bottom, AnkerSpacing.s6)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(AnkerColor.ground)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: AnkerSpacing.s2) {
                BlattUndoBar(coordinator: undo, weeks: weeks)
                if selection.isActive {
                    BlattBulkActionBar(
                        selection: selection,
                        tasks: today + overdue,
                        anchors: sheet.anchorLanes.compactMap(\.goal),
                        undo: undo
                    )
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                } else {
                    CaptureBar(week: sheet.week, weekStart: sheet.monday, fallbackDate: now)
                }
            }
            .padding(.horizontal, AnkerSpacing.screenPadding)
            .padding(.vertical, AnkerSpacing.s3)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
            .background(AnkerColor.ground)
            .animation(feedbackAnimation, value: undo.notice?.id)
        }
        .transaction { transaction in
            if reduceMotion { transaction.animation = nil }
        }
    }

    private var feedbackAnimation: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.18)
    }

    private var todaySectionTitle: some View {
        Text("Heute geplant")
            .ankerType(AnkerType.subheadline)
            .foregroundStyle(AnkerColor.ink)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func todaySectionActions(_ tasks: [AnkerTask]) -> some View {
        if !tasks.isEmpty {
            HStack(spacing: AnkerSpacing.s3) {
                Text("\(tasks.filter(\.isDone).count) von \(tasks.count)")
                    .ankerType(AnkerType.meta)
                    .foregroundStyle(AnkerColor.inkSecond)
                Spacer(minLength: AnkerSpacing.s2)
                BlattSelectButton(selection: selection)
            }
        }
    }

    private var todayMetaLine: TaskCard.MetaLine {
#if os(iOS)
        .anchor
#else
        .none
#endif
    }

    private var showsTodayAnchorNumber: Bool {
#if os(iOS)
        false
#else
        true
#endif
    }

    // MARK: - Noch offen aus dieser Woche

    /// Zwei Vorschauzeilen reichen zur Orientierung. Der Gesamtbestand bleibt am Kopf und
    /// am Öffnen-Knopf erkennbar. Eine aktive Auswahl erzwingt alle Zeilen und sperrt das
    /// Einklappen — auch „Alle" in der Sammelleiste kann dadurch nichts unsichtbar auswählen.
    private func overdueSection(_ tasks: [AnkerTask], showsSelectButton: Bool) -> some View {
        let isExpanded = showsAllOverdue || selection.isActive
        let visibleTasks = isExpanded ? tasks : Array(tasks.prefix(2))

        return VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
            HStack(spacing: AnkerSpacing.s3) {
                Button {
                    withAnimation(feedbackAnimation) { showsAllOverdue.toggle() }
                } label: {
                    HStack(spacing: AnkerSpacing.s2) {
                        Text("Noch offen")
                            .ankerType(AnkerType.bodyStrong)
                        Text(verbatim: "· \(tasks.count)")
                            .ankerType(AnkerType.meta)
                            .foregroundStyle(AnkerColor.inkSecond)
                        Spacer(minLength: AnkerSpacing.s2)
                        Image(.chevronRight)
                            .ankerIcon(AnkerIconSize.xs)
                            .rotationEffect(.degrees(isExpanded ? 90 : 0))
                            .accessibilityHidden(true)
                    }
                    .foregroundStyle(AnkerColor.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(selection.isActive)
                .accessibilityLabel("Noch offen aus dieser Woche · \(tasks.count)")
                .accessibilityValue(isExpanded ? "Alle Aufgaben sichtbar" : "Vorschau")
                .accessibilityHint(isExpanded ? "Offene Aufgaben einklappen" : "Alle offenen Aufgaben anzeigen")
                .accessibilityIdentifier("today.overdue.disclosure")

                if showsSelectButton {
                    BlattSelectButton(selection: selection)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(visibleTasks.enumerated()), id: \.element.id) { index, task in
                    if index > 0 { AnkerRule(weight: .row) }
                    TaskCard(
                        task: task,
                        showPriority: false,
                        metaLine: .none,
                        showsAnchorNumber: true,
                        isSelectionMode: selection.isActive,
                        isSelected: selection.contains(task),
                        onSelectionToggle: { selection.toggle(task) },
                        onStartSelection: { withAnimation(feedbackAnimation) { selection.start(with: task) } },
                        onUndoableAction: undo.present
                    )
                    .padding(.horizontal, AnkerSpacing.s3)
                }

                if !isExpanded, tasks.count > visibleTasks.count {
                    AnkerRule(weight: .row)
                    Button {
                        withAnimation(feedbackAnimation) { showsAllOverdue = true }
                    } label: {
                        HStack {
                            Text("Alle \(tasks.count) ansehen")
                                .ankerType(AnkerType.label)
                            Spacer(minLength: AnkerSpacing.s2)
                            Image(.chevronRight).ankerIcon(AnkerIconSize.xs)
                        }
                        .foregroundStyle(AnkerColor.ink)
                        .padding(.horizontal, AnkerSpacing.s4)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("today.overdue.showAll")
                }

                if isExpanded, !selection.isActive {
                    AnkerRule(weight: .row)
                    Button { moveToToday(tasks) } label: {
                        Text("Alle auf heute")
                            .ankerType(AnkerType.label)
                            .foregroundStyle(AnkerColor.accentInk)
                            .padding(.horizontal, AnkerSpacing.s4)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Alle offenen Aufgaben früherer Tage auf heute legen")
                    .accessibilityHint("Legt alle offenen Aufgaben früherer Tage dieser Woche auf heute")
                    .accessibilityIdentifier("today.overdue.moveAll")
                }
            }
            .ankerCard()
        }
    }

    /// Über `TaskActions.move`: der Anker bleibt, denn heute liegt in derselben Woche.
    private func moveToToday(_ tasks: [AnkerTask]) {
        guard !tasks.isEmpty else { return }
        let snapshots = tasks.map { TaskActions.snapshot($0) }
        for task in tasks {
            TaskActions.move(task, to: now, weeks: weeks, save: false, modelContext: modelContext)
        }
        modelContext.saveChanges()
        let message = tasks.count == 1
            ? String(localized: "1 Aufgabe auf heute gelegt")
            : String(localized: "\(tasks.count) Aufgaben auf heute gelegt")
        undo.present(TaskUndoNotice(message: message, snapshots: snapshots))
    }

    private func showsReviewPrompt(_ sheet: WeekSheet) -> Bool {
        guard let week = sheet.week, !week.isReviewed, !sheet.anchorLanes.isEmpty else { return false }
        return WeekActions.readiness(of: week, now: now).isArmed
    }

    // MARK: - Einmalige Frage nach den Erinnerungen

    /// Ohne Anstoß am Sonntag gibt es kein Ritual, und in den Einstellungen sucht kaum jemand.
    /// Deshalb fragt „Heute" **einmal**, sobald die Woche Anker hat. Ja schaltet beide
    /// Erinnerungen ein (sie kommen ohnehin nur, wenn sie etwas zu sagen haben), Nein beendet die
    /// Frage für immer. Im Testmodus und in Tests nie.
    private var showsReminderOffer: Bool {
        !reminderOfferAnswered
            && !weekStartReminderOn
            && !reviewReminderOn
            && !RitualReminderCenter.isInactiveInThisProcess
    }

    private var reminderOfferCard: some View {
        VStack(alignment: .leading, spacing: AnkerSpacing.s3) {
            Text("Soll Anchorit dich erinnern?")
                .ankerType(AnkerType.bodyStrong)
                .foregroundStyle(AnkerColor.ink)
            Text("Sonntags um 18 Uhr an den Rückblick, montags um 8 Uhr an neue Anker. Nur, wenn noch etwas offen ist. Die Uhrzeiten kannst du in den Einstellungen ändern.")
                .ankerType(AnkerType.body)
                .foregroundStyle(AnkerColor.inkSecond)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: AnkerSpacing.s2) {
                Button("Ja, erinnern", action: acceptReminderOffer)
                    .buttonStyle(AnkerButtonStyle.primary)
                Button("Nein, danke") { reminderOfferAnswered = true }
                    .buttonStyle(AnkerButtonStyle.quiet)
            }
        }
        .padding(AnkerSpacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ankerCard()
        .accessibilityElement(children: .contain)
    }

    /// Erst einschalten, dann fragen: dasselbe Vorgehen wie der Schalter in den Einstellungen.
    /// Verweigert das System, bleiben beide aus, und die Frage ist trotzdem beantwortet.
    private func acceptReminderOffer() {
        reminderOfferAnswered = true
        weekStartReminderOn = true
        reviewReminderOn = true
        Task {
            let granted = await RitualReminderCenter.shared.requestAuthorizationIfNeeded()
            if !granted {
                weekStartReminderOn = false
                reviewReminderOn = false
            }
            RitualReminderCenter.shared.scheduleSoon(delay: .zero)
        }
    }

    private var startWeekCard: some View {
        VStack(alignment: .leading, spacing: AnkerSpacing.s3) {
            Text("Was zählt diese Woche?")
                .ankerType(AnkerType.headline)
                .foregroundStyle(AnkerColor.ink)
            Text("Ein Anker ist etwas, das diese Woche nicht untergehen soll, etwa „Präsentation am Donnerstag“ oder „Wieder laufen gehen“. Dazu ein Satz, warum: „Ich will sicher auftreten.“ Aufgaben wie „Probelauf mit dem Team“ hängst du daran.")
                .ankerType(AnkerType.body)
                .foregroundStyle(AnkerColor.inkSecond)
            Button("Anker setzen", action: onStartWeek)
                .buttonStyle(AnkerButtonStyle.primary)
        }
        .padding(AnkerSpacing.s4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .ankerCard()
    }

    /// Die Vorwoche, solange sie Anker hat und noch nicht geprüft ist. Wer am Sonntag nicht
    /// dazu kam, findet den Rückblick am Montag hier — nicht nur am Sonntag selbst.
    private var unreviewedPreviousWeek: WeekSheet? {
        let monday = AnkerCalendar.weekInterval(containing: now).monday
        guard let previousMonday = AnkerCalendar.iso.date(byAdding: .weekOfYear, value: -1, to: monday) else { return nil }
        let previous = WeekSheet(monday: previousMonday, weeks: weeks, inbox: [])
        guard let week = previous.week, !week.isReviewed, !previous.anchorLanes.isEmpty else { return nil }
        return previous
    }

    private func reviewCard(title: LocalizedStringKey, detail: LocalizedStringKey, monday: Date) -> some View {
        Button { onReview(monday) } label: {
            HStack {
                VStack(alignment: .leading, spacing: AnkerSpacing.s0) {
                    Text(title)
                        .ankerType(AnkerType.bodyStrong)
                    Text(detail)
                        .ankerType(AnkerType.meta)
                        .foregroundStyle(AnkerColor.inkSecond)
                }
                Spacer()
                Text("Rückblick")
                    .ankerType(AnkerType.label)
                    .foregroundStyle(AnkerColor.ink)
            }
            .foregroundStyle(AnkerColor.ink)
            .padding(AnkerSpacing.s4)
            .ankerCard(fill: AnkerColor.surface, elevated: false)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
