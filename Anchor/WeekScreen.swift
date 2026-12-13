import SwiftData
import SwiftUI

/// Wie die Woche gezeigt wird. Beide Ansichten zeigen **dieselben** Daten — was in der einen
/// eingeplant wird, steht in der anderen.
enum WeekLayout: String, CaseIterable, Identifiable {
    /// iPhone: sieben Tageszeilen. Mac und iPad: das Raster, Zeile Anker, Spalte Tag.
    case byDay
    /// Eine Gruppe bzw. Spalte pro Anker.
    case byAnchor

    var id: String { rawValue }
}

/// Die Woche zum Planen.
struct WeekScreen: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \Week.monday) private var weeks: [Week]
    @Query(filter: #Predicate<AnkerTask> { $0.day == nil && $0.linkedGoal == nil }, sort: \AnkerTask.order)
    private var inbox: [AnkerTask]

    @AppStorage("weekLayout") private var layoutRaw = WeekLayout.byDay.rawValue
    @StateObject private var undo = TaskUndoCoordinator()
    /// Die Aufgabe, die auf dem iPhone gerade eingeplant wird: erst antippen, dann den Tag.
    /// Als Kennung gehalten, nicht als Objekt: wird die Aufgabe gelöscht, löst die Auswahl
    /// sich auf, statt auf ein gelöschtes Modell zu zeigen.
    @State private var placingID: UUID?
    @State private var showingRemindersImport = false
    @State private var isOverviewExpanded = false
    @State private var isUnplannedExpanded = false

    let weekStart: Date
    var now: Date = Date()
    var onPreviousWeek: () -> Void
    var onNextWeek: () -> Void
    var onToday: () -> Void
    var onOpenAnchor: (Goal) -> Void
    var onOpenDay: (Date) -> Void
    var onStartWeek: () -> Void
    /// Rückblick der angezeigten Woche. Auf Mac und iPad trägt ihn der Fensterkopf.
    var onReview: () -> Void = {}
    /// Auf Mac und iPad sitzt die Wochennavigation im Fensterkopf.
    var showsNavigation = true

    private var layout: Binding<WeekLayout> {
        Binding(
            get: { WeekLayout(rawValue: layoutRaw) ?? .byDay },
            set: { layoutRaw = $0.rawValue }
        )
    }

    private var isWide: Bool {
#if os(macOS)
        true
#else
        horizontalClass == .regular
#endif
    }

    /// Im Mac-Entwurf liegen Kopf, Wochenraster und Erfassung auf einem gemeinsamen Blatt.
    private var canvasColor: Color {
#if os(macOS)
        AnkerColor.card
#else
        AnkerColor.ground
#endif
    }

    var body: some View {
        let sheet = WeekSheet(monday: weekStart, weeks: weeks, inbox: inbox)

        VStack(spacing: 0) {
            header(sheet)
                .padding(.horizontal, AnkerSpacing.screenPadding)
                .padding(.top, AnkerSpacing.s3)
                .padding(.bottom, AnkerSpacing.s3)

            if isWide {
                switch layout.wrappedValue {
                case .byDay: WeekGrid(sheet: sheet, now: now, undo: undo, onOpenAnchor: onOpenAnchor, onOpenDay: onOpenDay)
                case .byAnchor: WeekColumns(sheet: sheet, now: now, undo: undo, onOpenAnchor: onOpenAnchor)
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: AnkerSpacing.s3) {
                        switch layout.wrappedValue {
                        case .byDay: phoneByDay(sheet)
                        case .byAnchor: phoneByAnchor(sheet)
                        }
                    }
                    .padding(.horizontal, AnkerSpacing.screenPadding)
                    .padding(.bottom, AnkerSpacing.s6)
                }
            }
        }
        .background(canvasColor)
        // Die Auswahl gilt für die angezeigte Woche. In einer anderen legte „Hierher" die
        // Aufgabe still dorthin und löste ihren Anker.
        .onChange(of: weekStart) { _, _ in
            placingID = nil
            isUnplannedExpanded = false
        }
        .onChange(of: placingID) { _, selected in
            // „Tag wählen“ aus der Ankeransicht muss auch den zugehörigen Vorrat öffnen.
            if selected != nil, placing?.day == nil { isUnplannedExpanded = true }
        }
        .sheet(isPresented: $showingRemindersImport) {
            NavigationStack { RemindersImportSheet() }
#if os(macOS)
                .frame(minWidth: 460, minHeight: 520)
#endif
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: AnkerSpacing.s2) {
                BlattUndoBar(coordinator: undo, weeks: weeks)
                CaptureBar(
                    week: sheet.week,
                    weekStart: sheet.monday,
                    fallbackDate: sheet.dates.first { BlattDates.isToday($0, now: now) } ?? sheet.monday
                )
                .frame(maxWidth: 640)
            }
            .padding(.horizontal, AnkerSpacing.screenPadding)
            .padding(.vertical, AnkerSpacing.s3)
            .background(canvasColor)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: undo.notice?.id)
        }
    }

    /// Die gewählte Aufgabe, solange es sie gibt.
    private var placing: AnkerTask? {
        guard let placingID else { return nil }
        var descriptor = FetchDescriptor<AnkerTask>(predicate: #Predicate { $0.id == placingID })
        descriptor.fetchLimit = 1
        do {
            guard let task = try modelContext.fetch(descriptor).first, !task.isDeleted else { return nil }
            return task
        } catch {
            return nil
        }
    }

    // MARK: - Kopf

    private func header(_ sheet: WeekSheet) -> some View {
        VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
            if showsNavigation {
                let headingLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: AnkerSpacing.s2))
                    : AnyLayout(HStackLayout(alignment: .center, spacing: AnkerSpacing.s2))
                headingLayout {
                    VStack(alignment: .leading, spacing: AnkerSpacing.s0) {
                        Text(verbatim: AnkerDateFormat.calendarWeek(sheet.isoWeek))
                            .ankerType(AnkerType.title2)
                            .foregroundStyle(AnkerColor.ink)
                        Text(verbatim: AnkerDateFormat.weekSpan(monday: sheet.monday, sunday: sheet.sunday))
                            .ankerType(AnkerType.meta)
                            .foregroundStyle(AnkerColor.inkSecond)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: AnkerSpacing.s1) {
                        WeekStepper(onPrevious: onPreviousWeek, onNext: onNextWeek, onToday: onToday,
                                    isCurrent: sheet.dates.contains { BlattDates.isToday($0, now: now) })
                        if sheet.week != nil {
                            Button(action: onReview) {
                                Image(.checkCircle)
                                    .ankerIcon(AnkerIconSize.m)
                                    .foregroundStyle(AnkerColor.inkSecond)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(sheet.week?.isReviewed == true ? String(localized: "Rückblick ansehen") : String(localized: "Rückblick"))
                            .help("Rückblick")
                        }
                    }
                }
            }
            let controls = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: AnkerSpacing.s2))
                : AnyLayout(HStackLayout(spacing: AnkerSpacing.s2))
            controls {
                AnkerSegmented(
                    options: [
                        (WeekLayout.byDay, isWide ? String(localized: "Raster") : String(localized: "Nach Tag")),
                        (WeekLayout.byAnchor, String(localized: "Nach Anker")),
                    ],
                    selection: layout,
                    accessibilityLabel: String(localized: "Darstellung der Woche"),
                    icons: isWide ? [.byDay: .grid, .byAnchor: .list] : [:]
                )
#if os(macOS)
                .frame(width: 232)
#else
                .frame(maxWidth: isWide ? 260 : .infinity)
#endif
                HStack(spacing: AnkerSpacing.s2) {
                    if isWide || dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                    if isWide && sheet.anchorLanes.count < 4 {
                        Button("Anker setzen", action: onStartWeek)
                            .buttonStyle(AnkerButtonStyle.secondary)
                    }
                    if RemindersImportModel.isAvailable || (!isWide && sheet.anchorLanes.count < 4) {
                        Menu {
                            if !isWide && sheet.anchorLanes.count < 4 {
                                Button("Anker setzen", action: onStartWeek)
                            }
                            if RemindersImportModel.isAvailable {
                                Button("Aus Erinnerungen importieren") { showingRemindersImport = true }
                            }
                        } label: {
                            Image(.more)
                                .ankerIcon(AnkerIconSize.m)
                                .foregroundStyle(AnkerColor.inkSecond)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("Wochenaktionen")
                        .help("Wochenaktionen")
                    }
                }
            }
        }
    }

    // MARK: - iPhone: nach Tag

    @ViewBuilder
    private func phoneByDay(_ sheet: WeekSheet) -> some View {
        if sheet.anchorLanes.isEmpty {
            Button(action: onStartWeek) {
                BlattEmptyNote(text: String(localized: "Noch keine Anker für diese Woche. Tippe hier, um sie zu setzen."))
            }
            .buttonStyle(.plain)
        } else {
            // Ankernamen bleiben auch ohne zugewiesene Aufgaben sichtbar. Das Raster
            // der optionalen Wochenübersicht zeigt nur Nummern und Tagesbelegung.
            BlattAnchorStrip(sheet: sheet, onSelect: onOpenAnchor, onAddAnchor: onStartWeek)

            VStack(alignment: .leading, spacing: AnkerSpacing.s1) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        isOverviewExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: AnkerSpacing.s2) {
                        Text("Wochenübersicht")
                            .ankerType(AnkerType.label)
                        Spacer(minLength: AnkerSpacing.s2)
                        Image(.chevronRight)
                            .ankerIcon(AnkerIconSize.xs)
                            .rotationEffect(.degrees(isOverviewExpanded ? 90 : 0))
                    }
                    .foregroundStyle(AnkerColor.inkSecond)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isOverviewExpanded ? String(localized: "Ausgeklappt") : String(localized: "Eingeklappt"))
                .accessibilityIdentifier("week.overview.toggle")

                if isOverviewExpanded {
                    WeekOverviewGrid(sheet: sheet, now: now)
                }
            }
        }

        let unplanned = sheet.unplanned
        if let placing, placing.day != nil {
            // Eine geplante Aufgabe wird umgelegt: der Hinweis steht oben, der Vorrat bleibt,
            // wie er ist.
            HStack {
                Text("Neuen Tag wählen: \(placing.title)")
                    .ankerType(AnkerType.caption)
                    .foregroundStyle(AnkerColor.accentInk)
                Spacer()
                Button { placingID = nil } label: {
                    Text("Abbrechen")
                        .ankerType(AnkerType.caption)
                        .foregroundStyle(AnkerColor.inkSecond)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, AnkerSpacing.s3)
            .frame(minHeight: 44)
            .ankerCard(fill: AnkerColor.accentTint, elevated: false)
        }
        if !unplanned.isEmpty || (placing != nil && placing?.day == nil) {
            VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                        isUnplannedExpanded.toggle()
                        if !isUnplannedExpanded, placing?.day == nil { placingID = nil }
                    }
                } label: {
                    HStack(spacing: AnkerSpacing.s2) {
                        Text("Noch ohne Tag")
                        Text(verbatim: String(unplanned.count))
                            .foregroundStyle(AnkerColor.inkSecond)
                            .monospacedDigit()
                        Spacer(minLength: AnkerSpacing.s2)
                        Image(.chevronRight)
                            .ankerIcon(AnkerIconSize.xs)
                            .rotationEffect(.degrees(isUnplannedExpanded ? 90 : 0))
                    }
                    .ankerType(AnkerType.label)
                    .foregroundStyle(AnkerColor.ink)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(isUnplannedExpanded ? String(localized: "Ausgeklappt") : String(localized: "Eingeklappt"))
                .accessibilityIdentifier("week.unplanned.toggle")

                if isUnplannedExpanded {
                    Text(verbatim: placing.flatMap { $0.day == nil ? String(localized: "Jetzt einen Tag wählen: \($0.title)") : nil } ?? String(localized: "Noch ohne Tag · antippen, dann Tag wählen"))
                        .ankerType(AnkerType.caption)
                        .foregroundStyle(AnkerColor.inkSecond)
                    FlowLayout(spacing: AnkerSpacing.s1h) {
                        ForEach(unplanned) { task in
                            let isOn = placingID == task.id
                            Button {
                                placingID = isOn ? nil : task.id
                            } label: {
                                HStack(spacing: AnkerSpacing.s1h) {
                                    Text(verbatim: sheet.anchorNumber(of: task).map(String.init) ?? "–")
                                        .ankerType(AnkerType.metaStrong)
                                        .monospacedDigit()
                                    Text(verbatim: task.title)
                                        .ankerType(AnkerType.meta)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .foregroundStyle(isOn ? AnkerColor.onAccent : AnkerColor.ink)
                                .padding(.horizontal, AnkerSpacing.s3)
                                .padding(.vertical, AnkerSpacing.s1)
                                .frame(minHeight: 44)
                                .ankerControl(fill: isOn ? AnkerColor.accentFill : AnkerColor.card, stroke: isOn ? nil : AnkerColor.divider)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isOn ? .isSelected : [])
                            .accessibilityHint("Antippen, dann einen Tag wählen")
                        }
                    }
                    .padding(.bottom, AnkerSpacing.s2)
                }
            }
            .padding(.horizontal, AnkerSpacing.s3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ankerLooseArea()
        }

        VStack(spacing: 0) {
            ForEach(Array(sheet.dates.enumerated()), id: \.offset) { index, date in
                if index > 0 { AnkerRule(weight: .row) }
                dayRow(sheet, index: index, date: date)
            }
        }
        .ankerCard()
    }

    private func dayRow(_ sheet: WeekSheet, index: Int, date: Date) -> some View {
        let isToday = BlattDates.isToday(date, now: now)
        let tasks = sheet.tasks(on: date)
        // Oben ausgerichtet: bei vielen Aufgaben stünde der Tag sonst mitten neben der Liste.
        return HStack(alignment: .top, spacing: AnkerSpacing.s2) {
            Button { onOpenDay(date) } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: isToday ? String(localized: "Heute") : BlattDates.weekdayNames[index])
                        .ankerType(AnkerType.caption)
                        .foregroundStyle(isToday ? AnkerColor.accentInk : AnkerColor.ink)
                    Text("\(AnkerDateFormat.dayNumber(date)).")
                        .ankerType(AnkerType.microLabel)
                        .foregroundStyle(AnkerColor.inkSecond)
                }
                .frame(width: 44, alignment: .leading)
                .frame(minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(AnkerDateFormat.weekdayLongWithDayMonth(date)) öffnen")

            FlowLayout(spacing: AnkerSpacing.s1) {
                ForEach(tasks) { task in
                    TaskChip(
                        task: task,
                        number: sheet.anchorNumber(of: task).map(String.init) ?? "–",
                        onPick: task.isDone ? nil : {
                            placingID = placingID == task.id ? nil : task.id
                        },
                        isPicked: placingID == task.id,
                        onUndoableAction: undo.present
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let placing, !(placing.day.map { AnkerCalendar.storedDay($0, isOn: date) } ?? false) {
                Button("Hierher") {
                    let snapshot = TaskActions.snapshot(placing)
                    TaskActions.place(placing, on: date, goalID: placing.linkedGoal?.id, weeks: weeks, modelContext: modelContext)
                    undo.present(TaskUndoNotice(message: String(localized: "Auf \(AnkerDateFormat.weekdayLong(date)) gelegt"), snapshots: [snapshot]))
                    placingID = nil
                }
                .buttonStyle(AnkerButtonStyle.accent)
                .accessibilityLabel("\(placing.title) auf \(AnkerDateFormat.weekdayLong(date)) legen")
            }
        }
        .padding(.vertical, AnkerSpacing.s2)
        .padding(.horizontal, AnkerSpacing.s3)
        .frame(minHeight: 48)
        .background(isToday ? AnkerColor.todayTint : Color.clear)
    }

    // MARK: - iPhone: nach Anker

    @ViewBuilder
    private func phoneByAnchor(_ sheet: WeekSheet) -> some View {
        ForEach(sheet.lanes) { lane in
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    if let goal = lane.goal { onOpenAnchor(goal) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: AnkerSpacing.s2) {
                        Text(verbatim: lane.numberLabel)
                            .ankerType(AnkerType.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(lane.isLoose ? AnkerColor.inkTertiary : AnkerColor.ink)
                            .frame(width: 22, alignment: .leading)
                        Text(verbatim: lane.title)
                            .ankerType(AnkerType.bodyStrong)
                            .foregroundStyle(AnkerColor.ink)
                        Spacer()
                        Text(verbatim: lane.isLoose ? BlattCount.tasks(lane.tasks.count) : String(localized: "\(lane.doneCount) von \(lane.tasks.count)"))
                            .ankerType(AnkerType.caption)
                            .monospacedDigit()
                            .foregroundStyle(AnkerColor.inkSecond)
                    }
                    .padding(.horizontal, AnkerSpacing.s3)
                    .padding(.top, AnkerSpacing.s3)
                    .padding(.bottom, AnkerSpacing.s2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(lane.isLoose)

                ForEach(lane.tasks) { task in
                    HStack(spacing: AnkerSpacing.s2) {
                        TaskChip(task: task, showsCheckbox: true, onUndoableAction: undo.present)
                        Spacer(minLength: AnkerSpacing.s2)
                        if task.day == nil && !task.isDone {
                            Button {
                                placingID = task.id
                                layout.wrappedValue = .byDay
                            } label: {
                                Text("Tag wählen")
                                    .ankerType(AnkerType.caption)
                                    .foregroundStyle(AnkerColor.accentInk)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        } else if let day = task.day {
                            let date = AnkerCalendar.nominalDate(of: day)
                            Text(verbatim: BlattDates.isToday(date, now: now) ? String(localized: "Heute") : AnkerDateFormat.weekdayShort(date))
                                .ankerType(AnkerType.caption)
                                .foregroundStyle(BlattDates.isToday(date, now: now) ? AnkerColor.accentInk : AnkerColor.inkSecond)
                        }
                    }
                    .padding(.horizontal, AnkerSpacing.s3)
                    .frame(minHeight: 36)
                }
                Spacer(minLength: AnkerSpacing.s2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(LaneSurface(isLoose: lane.isLoose))
        }
    }
}

/// Ein Anker ist eine Karte, „ohne Anker" ein gestrichelter Bereich.
struct LaneSurface: ViewModifier {
    let isLoose: Bool

    func body(content: Content) -> some View {
        if isLoose {
            content.ankerLooseArea()
        } else {
            content.ankerCard()
        }
    }
}

/// ‹  Heute  › — der eine Zeitnavigator.
struct WeekStepper: View {
    var onPrevious: () -> Void
    var onNext: () -> Void
    var onToday: () -> Void
    var isCurrent: Bool

    var body: some View {
        HStack(spacing: AnkerSpacing.s1h) {
            stepButton(.chevronLeft, label: "Vorherige Woche", action: onPrevious)
            if !isCurrent {
                Button("Heute", action: onToday)
                    .buttonStyle(AnkerButtonStyle.secondary)
                    // Sonst drückt der große Wochentitel den Knopf auf dem iPhone zu einem
                    // schmalen, hohen Streifen ohne lesbare Beschriftung zusammen.
                    .fixedSize()
                    .accessibilityLabel("Zur laufenden Woche")
            }
            stepButton(.chevronRight, label: "Nächste Woche", action: onNext)
        }
    }

    private func stepButton(_ icon: AnkerIcon, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(icon)
                .ankerIcon(AnkerIconSize.s)
                .foregroundStyle(AnkerColor.ink)
                .frame(width: 40, height: 40)
                .ankerControl(fill: AnkerColor.surface, stroke: nil)
#if os(iOS)
                // Die Kachel bleibt 40pt, die Tippfläche ist Apples Mindestmaß.
                .frame(minWidth: 44, minHeight: 44)
#endif
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Der Überblick oben auf dem iPhone: vier Anker × sieben Tage, Zahl = Aufgaben an dem Tag.
/// Hellblau heißt geplant, dunkelblau alles erledigt — wo die Woche zu voll oder zu leer ist,
/// sieht man auf einen Blick.
struct WeekOverviewGrid: View {
    let sheet: WeekSheet
    let now: Date

    var body: some View {
        Grid(horizontalSpacing: AnkerSpacing.s1, verticalSpacing: AnkerSpacing.s1) {
            GridRow {
                Color.clear.frame(width: 16, height: 1)
                ForEach(Array(sheet.dates.enumerated()), id: \.offset) { index, date in
                    Text(verbatim: BlattDates.weekdayNames[index])
                        .ankerType(AnkerType.microLabel)
                        .foregroundStyle(BlattDates.isToday(date, now: now) ? AnkerColor.accentInk : AnkerColor.inkSecond)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(sheet.anchorLanes) { lane in
                GridRow {
                    Text(verbatim: lane.numberLabel)
                        .ankerType(AnkerType.caption)
                        .monospacedDigit()
                        .foregroundStyle(AnkerColor.ink)
                    ForEach(Array(sheet.dates.enumerated()), id: \.offset) { _, date in
                        cell(sheet.tasks(in: lane, on: date), isToday: BlattDates.isToday(date, now: now))
                    }
                }
            }
        }
        .padding(AnkerSpacing.s3)
        .ankerCard()
        // Ein Element pro Anker statt vierzig Zellen: „Anker 1, Launch: Montag 2 Aufgaben, 1 erledigt; …"
        .accessibilityElement(children: .contain)
        .accessibilityLabel(overviewLabel)
        .accessibilityChildren {
            ForEach(sheet.anchorLanes) { lane in
                Text(verbatim: rowLabel(lane))
            }
        }
    }

    private var overviewLabel: String {
        let count = sheet.anchorLanes.count
        return count == 1
            ? String(localized: "Überblick: ein Anker über sieben Tage")
            : String(localized: "Überblick: \(count) Anker über sieben Tage")
    }

    private func rowLabel(_ lane: WeekSheet.Lane) -> String {
        let days = sheet.dates.map { date -> String in
            let tasks = sheet.tasks(in: lane, on: date)
            let name = AnkerDateFormat.weekdayLong(date)
            guard !tasks.isEmpty else { return String(localized: "\(name) keine") }
            let done = tasks.filter(\.isDone).count
            return String(localized: "\(name) \(BlattCount.tasks(tasks.count)), \(done) erledigt")
        }
        return String(localized: "Anker \(lane.numberLabel), \(lane.title): \(days.joined(separator: "; "))")
    }

    private func cell(_ tasks: [AnkerTask], isToday: Bool) -> some View {
        let done = tasks.filter(\.isDone).count
        let allDone = !tasks.isEmpty && done == tasks.count
        return Text(verbatim: tasks.isEmpty ? "" : "\(tasks.count)")
            .ankerType(AnkerType.caption)
            .monospacedDigit()
            .foregroundStyle(allDone ? AnkerColor.onAccent : AnkerColor.accentInk)
            .frame(maxWidth: .infinity, minHeight: 22)
            .background(
                allDone ? AnkerColor.accentFill : (tasks.isEmpty ? AnkerColor.surface : AnkerColor.accentTint),
                in: RoundedRectangle(cornerRadius: AnkerRadius.cell, style: .continuous)
            )
            .overlay {
                if isToday {
                    RoundedRectangle(cornerRadius: AnkerRadius.cell, style: .continuous)
                        .strokeBorder(AnkerColor.accentMark, lineWidth: AnkerBorder.hairline)
                }
            }
    }
}

// MARK: - Mac und iPad: das Raster

/// Zeile = Anker, Spalte = Tag, rechts der Vorrat „ohne Tag". Ziehen setzt Tag **und** Anker.
struct WeekGrid: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Week.monday) private var weeks: [Week]

    let sheet: WeekSheet
    let now: Date
    @ObservedObject var undo: TaskUndoCoordinator
    var onOpenAnchor: (Goal) -> Void
    var onOpenDay: (Date) -> Void

    private struct DropTarget: Equatable {
        let laneID: String
        let date: Date?
    }

    @State private var targetedCell: DropTarget?

    private let gridCoordinateSpace = "weekGridViewport"

#if os(macOS)
    /// Lesbare Titel haben Vorrang vor sieben zusammengedrückten Spalten. Die Anker
    /// bleiben beim waagerechten Scrollen sichtbar, der Vorrat erhält etwas mehr Platz.
    private let looseColumn: CGFloat = 168
    private let minimumDayColumn: CGFloat = 144
#else
    private let looseColumn: CGFloat = 116
    private let minimumDayColumn: CGFloat = 84
#endif

    /// Auf dem Mac bleibt die Ankerspalte schmal, damit der Platz den Aufgaben zugutekommt.
    static func anchorColumnWidth(for available: CGFloat) -> CGFloat {
#if os(macOS)
        min(180, max(150, (available * 0.15).rounded()))
#else
        min(210, max(150, (available * 0.18).rounded()))
#endif
    }

    var body: some View {
        GeometryReader { proxy in
            // Die Polsterung liegt außen, die Breite kommt aus dem Fenster: so füllt das Raster
            // den Platz, statt bei breitem Fenster in der Mitte zu hängen.
            let available = max(0, proxy.size.width - 2 * AnkerSpacing.screenPadding)
            let anchorColumn = Self.anchorColumnWidth(for: available)
            let minimum = anchorColumn + looseColumn + 7 * minimumDayColumn
            let gridWidth = max(available, minimum)
            // Ein gemeinsames Maß verhindert, dass längere Titel einzelne HStacks anders
            // aufteilen als die Datumszeile oder die anderen Anker.
            let dayColumn = (gridWidth - anchorColumn - looseColumn) / 7
            ScrollView(available < minimum ? [.vertical, .horizontal] : .vertical) {
                VStack(spacing: 0) {
                    headerRow(anchorColumn: anchorColumn, dayColumn: dayColumn)
                    AnkerRule(weight: .row)
                    ForEach(Array(sheet.lanes.enumerated()), id: \.element.id) { index, lane in
                        if index > 0 { AnkerRule(weight: .row) }
                        row(lane, anchorColumn: anchorColumn, dayColumn: dayColumn)
                    }
                }
                .ankerCard(elevated: false)
                .frame(width: gridWidth)
                .padding(.horizontal, AnkerSpacing.screenPadding)
                .padding(.bottom, AnkerSpacing.s4)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
            .coordinateSpace(name: gridCoordinateSpace)
        }
        .onChange(of: sheet.monday) { _, _ in targetedCell = nil }
    }

    private func headerRow(anchorColumn: CGFloat, dayColumn: CGFloat) -> some View {
        HStack(spacing: 0) {
            pinnedAnchorColumn(fill: .clear) {
                Color.clear.frame(width: anchorColumn, height: 40)
            }
            ForEach(Array(sheet.dates.enumerated()), id: \.offset) { index, date in
                let isToday = BlattDates.isToday(date, now: now)
                Button { onOpenDay(date) } label: {
                    HStack(spacing: AnkerSpacing.s1) {
                        Text(verbatim: isToday ? String(localized: "Heute") : BlattDates.weekdayNames[index])
                            .foregroundStyle(isToday ? AnkerColor.accentInk : AnkerColor.ink)
                        Text("\(AnkerDateFormat.dayNumber(date)).")
                            .foregroundStyle(AnkerColor.inkSecond)
                            .monospacedDigit()
                    }
                    .ankerType(AnkerType.caption)
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .background(isToday ? AnkerColor.todayTint : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(width: dayColumn)
            }
            Text("Ohne Tag")
                .ankerType(AnkerType.caption)
                .foregroundStyle(AnkerColor.inkSecond)
                .frame(width: looseColumn, height: 40)
                .background(AnkerColor.surface)
                .ankerEdge(.leading, color: AnkerColor.cardDivider)
        }
    }

    private func row(_ lane: WeekSheet.Lane, anchorColumn: CGFloat, dayColumn: CGFloat) -> some View {
        HStack(alignment: .top, spacing: 0) {
            pinnedAnchorColumn(fill: lane.isLoose ? AnkerColor.surface.opacity(0.5) : .clear) {
                laneHeader(lane)
                    .frame(width: anchorColumn, alignment: .topLeading)
            }
            ForEach(Array(sheet.dates.enumerated()), id: \.offset) { _, date in
                cell(lane, date: date)
                    .frame(width: dayColumn)
                    .background(BlattDates.isToday(date, now: now) ? AnkerColor.todayTint : Color.clear)
                    .ankerEdge(.leading, color: AnkerColor.cardDivider.opacity(0.55))
            }
            cell(lane, date: nil)
                .frame(width: looseColumn)
                .background(AnkerColor.surface)
                .ankerEdge(.leading, color: AnkerColor.cardDivider)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: 96)
        .background(lane.isLoose ? AnkerColor.surface.opacity(0.5) : Color.clear)
    }

    /// Nur die Darstellung wird verschoben; der Effekt schreibt keinen Scrollwert in den
    /// View-Zustand und löst so keine zusätzliche Layout-Runde pro Scroll-Frame aus.
    /// Der Hintergrund deckt vorbeiziehende Aufgaben einschließlich des linken Randes ab.
    @ViewBuilder
    private func pinnedAnchorColumn<Content: View>(
        fill: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
#if os(macOS)
        let leadingInset = AnkerSpacing.screenPadding
        let coordinateSpace = gridCoordinateSpace
        content()
            .background {
                AnkerColor.card
                    .overlay(fill)
                    .padding(.leading, -leadingInset)
            }
            .ankerEdge(.trailing, color: AnkerColor.cardDivider)
            .visualEffect { view, geometry in
                view.offset(x: max(0, leadingInset - geometry.frame(in: .named(coordinateSpace)).minX))
            }
            .zIndex(1)
#else
        content()
#endif
    }

    private func laneHeader(_ lane: WeekSheet.Lane) -> some View {
        Button {
            if let goal = lane.goal { onOpenAnchor(goal) }
        } label: {
            VStack(alignment: .leading, spacing: AnkerSpacing.s1) {
                HStack(alignment: .firstTextBaseline, spacing: AnkerSpacing.s2) {
                    Text(verbatim: lane.numberLabel)
                        .ankerType(AnkerType.subheadline)
                        .foregroundStyle(lane.isLoose ? AnkerColor.inkTertiary : AnkerColor.ink)
                    Text(verbatim: lane.title)
                        .ankerType(AnkerType.bodyStrong)
                        .foregroundStyle(AnkerColor.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let why = lane.why {
                    Text(verbatim: why)
                        .ankerType(AnkerType.caption)
                        .foregroundStyle(AnkerColor.inkSecond)
                        .fixedSize(horizontal: false, vertical: true)
                } else if lane.isLoose {
                    Text("Muss sein, zählt nicht zur Woche.")
                        .ankerType(AnkerType.caption)
                        .foregroundStyle(AnkerColor.inkSecond)
                }
                if !lane.isLoose {
                    Text("\(lane.doneCount) von \(lane.tasks.count) erledigt")
                        .ankerType(AnkerType.meta)
                        .foregroundStyle(AnkerColor.inkSecond)
                        .monospacedDigit()
                        .padding(.top, AnkerSpacing.s1)
                }
            }
            .padding(AnkerSpacing.s3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(lane.isLoose)
    }

    private func cell(_ lane: WeekSheet.Lane, date: Date?) -> some View {
        let target = DropTarget(laneID: lane.id, date: date)
        let isTargeted = targetedCell == target
        return VStack(alignment: .leading, spacing: AnkerSpacing.s1) {
            ForEach(sheet.tasks(in: lane, on: date)) { task in
                TaskChip(task: task, compact: true, showsCheckbox: true, onUndoableAction: undo.present)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, AnkerSpacing.s1)
        .padding(.vertical, AnkerSpacing.s2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isTargeted ? AnkerColor.accentTint : Color.clear)
        .overlay {
            if isTargeted {
                RoundedRectangle(cornerRadius: AnkerRadius.cell, style: .continuous)
                    .strokeBorder(AnkerColor.accentMark, lineWidth: AnkerBorder.focus)
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ -> Bool in
            targetedCell = nil
            return drop(items, on: date, goal: lane.goal)
        } isTargeted: { isTargeted in
            if isTargeted {
                targetedCell = target
            } else if targetedCell == target {
                targetedCell = nil
            }
        }
    }

    /// Snapshot vor der Mutation, damit „Rückgängig" die Aufgabe genau zurücklegt.
    private func drop(_ items: [String], on date: Date?, goal: Goal?) -> Bool {
        guard let task = WeekDropSupport.task(from: items, modelContext: modelContext) else { return false }
        let id = task.id
        let snapshot = TaskActions.snapshot(task)
        // Der Hinweis nur, wenn sich etwas geändert hat: ein Chip in seiner eigenen Zelle meldete
        // sonst „Auf X gelegt" samt Rückgängig, ohne dass etwas geschehen war.
        var changed = false
        let placed = BlattDrop.place(items, on: date, goal: goal, weeks: weeks, modelContext: modelContext) { _ in
            changed = true
        }
        TaskDragEvents.end(taskID: id)
        if placed && changed {
            let fallback = date.map { String(localized: "Auf \(AnkerDateFormat.weekdayLong($0)) gelegt") } ?? String(localized: "Ohne Tag gelegt")
            let message = WeekDropSupport.message(for: task, in: sheet, fallback: fallback)
            undo.present(TaskUndoNotice(message: message, snapshots: [snapshot]))
        }
        return placed
    }
}

/// Gemeinsames der beiden Drop-Ziele der Woche.
enum WeekDropSupport {
    @MainActor
    static func task(from items: [String], modelContext: ModelContext) -> AnkerTask? {
        guard let raw = items.first, let id = UUID(uuidString: raw) else { return nil }
        return try? modelContext.fetch(FetchDescriptor<AnkerTask>(predicate: #Predicate { $0.id == id })).first
    }

    /// Ohne Tag und ohne Anker liegt eine Aufgabe im Eingang — und den zeigt nur die laufende
    /// Woche. In einer anderen Woche verschwand die Aufgabe deshalb mit „Ohne Anker gelegt";
    /// der Hinweis sagt jetzt, wo sie ist.
    @MainActor
    static func message(for task: AnkerTask, in sheet: WeekSheet, fallback: String) -> String {
        guard task.day == nil, task.linkedGoal == nil, !sheet.includesInbox else { return fallback }
        return String(localized: "In den Eingang gelegt")
    }
}

/// Zählwörter mit richtiger Einzahl.
enum BlattCount {
    static func tasks(_ count: Int) -> String {
        count == 1 ? String(localized: "1 Aufgabe") : String(localized: "\(count) Aufgaben")
    }
}

// MARK: - Mac und iPad: nach Anker

/// Eine Spalte pro Anker, rechts „ohne Anker". Ablegen auf einer Spalte setzt den Anker.
struct WeekColumns: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Week.monday) private var weeks: [Week]

    let sheet: WeekSheet
    let now: Date
    @ObservedObject var undo: TaskUndoCoordinator
    var onOpenAnchor: (Goal) -> Void

    @State private var targetedLaneID: String?

    var body: some View {
        GeometryReader { proxy in
            let available = max(0, proxy.size.width - 2 * AnkerSpacing.screenPadding)
            let count = max(1, sheet.lanes.count)
            let gaps = CGFloat(count - 1) * AnkerSpacing.s3
            let width = max(170, (available - gaps) / CGFloat(count))
            let minimum = CGFloat(count) * width + gaps
            ScrollView(available < minimum ? [.vertical, .horizontal] : .vertical) {
                HStack(alignment: .top, spacing: AnkerSpacing.s3) {
                    ForEach(sheet.lanes) { lane in
                        column(lane)
                            .frame(width: width)
                    }
                }
                .padding(.horizontal, AnkerSpacing.screenPadding)
                .padding(.bottom, AnkerSpacing.s4)
                .frame(minHeight: proxy.size.height, alignment: .top)
            }
        }
        .onChange(of: sheet.monday) { _, _ in targetedLaneID = nil }
    }

    @ViewBuilder
    private func dayLabel(for task: AnkerTask) -> some View {
        if let day = task.day {
            let date = AnkerCalendar.nominalDate(of: day)
            let isToday = BlattDates.isToday(date, now: now)
            Text(verbatim: isToday ? String(localized: "Heute") : AnkerDateFormat.weekdayShort(date))
                .ankerType(AnkerType.microLabel)
                .foregroundStyle(isToday ? AnkerColor.accentInk : AnkerColor.inkSecond)
        } else {
            Text("Ohne Tag")
                .ankerType(AnkerType.microLabel)
                .foregroundStyle(AnkerColor.inkTertiary)
        }
    }

    private func column(_ lane: WeekSheet.Lane) -> some View {
        VStack(alignment: .leading, spacing: AnkerSpacing.s3) {
            Button {
                if let goal = lane.goal { onOpenAnchor(goal) }
            } label: {
                VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: lane.numberLabel)
                            .ankerType(AnkerType.title3)
                            .foregroundStyle(lane.isLoose ? AnkerColor.inkTertiary : AnkerColor.ink)
                        Spacer()
                        Text(verbatim: lane.isLoose ? BlattCount.tasks(lane.tasks.count) : String(localized: "\(lane.doneCount) von \(lane.tasks.count)"))
                            .ankerType(AnkerType.caption)
                            .monospacedDigit()
                            .foregroundStyle(AnkerColor.inkSecond)
                    }
                    Text(verbatim: lane.title)
                        .ankerType(AnkerType.subheadline)
                        .foregroundStyle(AnkerColor.ink)
                    if let why = lane.why {
                        Text(verbatim: why)
                            .ankerType(AnkerType.caption)
                            .foregroundStyle(AnkerColor.inkSecond)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(lane.isLoose)

            VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                ForEach(lane.tasks) { task in
                    // Der Tag steht über dem Chip, nicht daneben: in schmalen Spalten (iPad mit
                    // Seitenleiste) blieb dem Titel neben „Heute" sonst kaum Breite.
                    VStack(alignment: .leading, spacing: AnkerSpacing.s0) {
                        dayLabel(for: task)
                        TaskChip(task: task, compact: true, showsCheckbox: true, onUndoableAction: undo.present)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(AnkerSpacing.s4)
        .frame(maxWidth: .infinity, minHeight: 320, alignment: .topLeading)
        .modifier(LaneSurface(isLoose: lane.isLoose))
        .overlay {
            if targetedLaneID == lane.id {
                RoundedRectangle(cornerRadius: AnkerRadius.card, style: .continuous)
                    .strokeBorder(AnkerColor.accentMark, lineWidth: AnkerBorder.focus)
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            targetedLaneID = nil
            guard let task = WeekDropSupport.task(from: items, modelContext: modelContext) else { return false }
            TaskDragEvents.end(taskID: task.id)
            guard task.linkedGoal?.id != lane.goal?.id else { return true }
            let snapshot = TaskActions.snapshot(task)
            TaskActions.link(task, to: lane.goal, modelContext: modelContext)
            let fallback = lane.goal == nil ? String(localized: "Ohne Anker gelegt") : String(localized: "An Anker \(lane.numberLabel) gehängt")
            undo.present(TaskUndoNotice(
                message: WeekDropSupport.message(for: task, in: sheet, fallback: fallback),
                snapshots: [snapshot]
            ))
            return true
        } isTargeted: { isTargeted in
            if isTargeted {
                targetedLaneID = lane.id
            } else if targetedLaneID == lane.id {
                targetedLaneID = nil
            }
        }
    }
}
