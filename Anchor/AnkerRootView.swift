import SwiftData
import SwiftUI

/// Verteilt auf Onboarding, iPhone-Layout (Tabs unten) und Fensterlayout (Mac, iPad).
///
/// Die Seitenleiste trägt die Zeit, der Fensterkopf die Bereiche Heute, Woche und Archiv.
/// Eingeklappt übernimmt ein Schrittschalter die Wochennavigation. Diese Ansicht legt **nichts** an — weder beim
/// Start noch beim Blättern. Wochen und Tage entstehen erst, wenn etwas geschrieben wird;
/// vorher entstanden auf jedem neuen Gerät Duplikate, bevor der iCloud-Import ankam.
struct AnkerRootView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.horizontalSizeClass) private var horizontalClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage("onboardingVersion") private var onboardingVersion = 0
    @AppStorage(AppSettingsKey.startupViewMode) private var startupViewRaw = StartupViewMode.lastView.rawValue

    @ObservedObject var cloudSyncStatus: CloudSyncStatusCenter = .shared

    let weeks: [Week]

    @SceneStorage("navigation") private var storedNavigation: String?
    @State private var navigation = AnkerNavigationState()
    @State private var restoredNavigation = false

    /// Pro Gerät gemerkt: wer die Leiste einklappt, will sie beim nächsten Start nicht
    /// wieder offen sehen.
    @AppStorage("sidebarVisible") private var isSidebarVisible = true
    @State private var showingSearch = false
    @State private var showingSettings = false
    @State private var weekStartTarget: Date?
    @State private var reviewTarget: Date?
    /// Die Uhr der Oberfläche. Ein `Date()` als Vorgabewert in den Bildschirmen blieb über
    /// Nacht stehen: „Heute" zeigte gestern, und die Erfassung legte auf gestern. Aktualisiert
    /// beim Aktivwerden, beim Tageswechsel und bei Zeitsprüngen (Zeitzone, Uhr gestellt).
    @State private var now = Date()

    private let requiredOnboardingVersion = 2

    private var needsOnboarding: Bool {
        !WeekPlanning.hasContent(in: weeks, modelContext: modelContext) && !hasCompletedOnboarding
    }

    private var isAwaitingFirstSync: Bool {
        guard CloudSyncPreference.activeAtLaunch else { return false }
        switch cloudSyncStatus.phase {
        case .starting, .ready, .syncing: return true
        case .pendingExport, .synced, .issue, .disabled: return false
        }
    }

    private var isWide: Bool {
#if os(macOS)
        true
#else
        horizontalClass == .regular
#endif
    }

    var body: some View {
        Group {
            if !restoredNavigation {
                // Den gespeicherten Zustand auflösen, bevor SwiftUI einen Navigationsstapel
                // anlegt. Sonst startet der Stapel mit „Heute“ und leerem Pfad und wird noch
                // während seines Aufbaus auf die zuletzt geöffnete Ansicht umgestellt.
                AnkerColor.ground
#if os(macOS)
                    .frame(minWidth: 960, minHeight: 620)
#endif
                    .accessibilityHidden(true)
            } else if needsOnboarding {
                OnboardingView(
                    weekIntervalTitle: currentWeekTitle,
                    isAwaitingFirstSync: isAwaitingFirstSync,
                    onCreateAnchors: completeOnboarding(with:),
                    onSkip: skipOnboarding
                )
            } else if isWide {
                windowContent
            } else {
#if os(iOS)
                phoneContent
#else
                windowContent
#endif
            }
        }
        .tint(AnkerColor.accentMark)
        .sheet(isPresented: $showingSearch) {
            SearchSheet(weeks: weeks) { open($0) }
        }
        .sheet(isPresented: $showingSettings) {
            NavigationStack { SettingsView() }
        }
        .sheet(item: Binding(get: { weekStartTarget.map(IdentifiedDate.init) }, set: { weekStartTarget = $0?.date })) { target in
            sheetFrame { WeekStartScreen(weekStart: target.date) }
        }
        .sheet(item: Binding(get: { reviewTarget.map(IdentifiedDate.init) }, set: { reviewTarget = $0?.date })) { target in
            sheetFrame { ReviewScreen(weekStart: target.date) }
        }
        .task { restoreNavigationIfPossible() }
        // Aufräumen nach dem Sync — aber erst, wenn kein Import mehr läuft.
        //
        // Mitten in einem Import kommen Wochen vor ihren Tagen an; ein Aufräumen in diesem
        // Moment sieht einen halben Bestand. Der Schlüssel wechselt bei jeder Remote-Änderung und
        // beim Ende eines Imports, die kurze Pause bündelt Serien von Änderungen.
        .task(id: maintenanceTrigger) {
            // Vor dem ersten Import dieser Sitzung sähe das Aufräumen nur den lokalen Bestand.
            guard !CloudSyncConfiguration.usesCloudKit || cloudSyncStatus.hasCompletedImportThisSession else { return }
            guard cloudSyncStatus.phase != .syncing else { return }
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled, cloudSyncStatus.phase != .syncing else { return }
            StoreMaintenance.run(modelContext: modelContext)
        }
        .task(id: restoredNavigation ? navigation : nil) { [navigation, restoredNavigation] in
            // Auch „bereit“ gehört zum Schlüssel: Selbst ohne Zielwechsel wird erst nach
            // der Wiederherstellung gespeichert, nie der vorläufige Startzustand.
            guard restoredNavigation, !Task.isCancelled, navigation == self.navigation else { return }
            let encoded = navigation.encoded
            if storedNavigation != encoded {
                storedNavigation = encoded
            }
        }
        .onOpenURL { url in
            var target = navigation
            guard target.apply(url, now: now) else { return }
            // `anchorit://review` öffnet den Rückblick der Woche, nicht nur einen Bereich.
            if target.destination == .review {
                target.select(.week)
                reviewTarget = target.weekStart
            }
            if navigation != target { navigation = target }
            restoredNavigation = true
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { refreshNow() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            // Kommt auf einem beliebigen Thread an; der Zustand gehört dem Hauptthread.
            Task { @MainActor in refreshNow() }
        }
#if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshNow()
        }
#endif
        .focusedSceneValue(\.ankerNavigation, !restoredNavigation || needsOnboarding ? nil : navigationBinding)
        .focusedSceneValue(\.ankerSceneActions, !restoredNavigation || needsOnboarding ? nil : sceneActions)
    }

    private var maintenanceTrigger: String {
        "\(cloudSyncStatus.remoteChangeCount)-\(cloudSyncStatus.phase == .syncing)-\(cloudSyncStatus.hasCompletedImportThisSession)"
    }

    /// Für die Menübefehle: Setzen und Rückblick gelten der angezeigten Woche, auf Heute der
    /// laufenden.
    private var sceneActions: AnkerSceneActions {
        AnkerSceneActions(
            showSearch: { showingSearch = true },
            startWeek: { weekStartTarget = commandWeekStart },
            review: { reviewTarget = commandWeekStart }
        )
    }

    private var commandWeekStart: Date {
        navigation.topLevel == .week
            ? navigation.weekStart
            : AnkerCalendar.weekInterval(containing: now).monday
    }

    private func refreshNow() {
        let fresh = Date()
        // Nur bei einem neuen Kalendertag neu zeichnen — sonst bei jedem Aktivwerden.
        guard !AnkerCalendar.isSameDay(fresh, now) else { return }
        let wasOnToday = AnkerCalendar.isSameDay(navigation.dayDate, now)
        let wasOnCurrentWeek = AnkerCalendar.weekKey(containing: navigation.weekStart) == AnkerCalendar.weekKey(containing: now)
        now = fresh
        // Wer auf „heute" stand, steht danach wieder auf heute — nicht auf gestern.
        var target = navigation
        if wasOnToday { target.dayDate = fresh }
        if wasOnCurrentWeek && !target.isPushed {
            target.weekStart = AnkerCalendar.weekInterval(containing: fresh).monday
        }
        if navigation != target { navigation = target }
    }

    private func sheetFrame<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
#if os(macOS)
            .frame(minWidth: 520, minHeight: 620)
#endif
    }

    // MARK: - iPhone

#if os(iOS)
    private var phoneContent: some View {
        NavigationStack(path: pushedPath) {
            topLevel
                .safeAreaInset(edge: .top, spacing: 0) { phoneHeader(showsBack: false) }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    AnkerTabBar(selection: topLevelSelection)
                }
                .refreshable { await cloudSyncStatus.requestSync() }
                .toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: AppDestination.self) { destination in
                    detail(destination)
                        .safeAreaInset(edge: .top, spacing: 0) { phoneHeader(showsBack: true) }
                        .toolbar(.hidden, for: .navigationBar)
                }
        }
    }

    private func phoneHeader(showsBack: Bool) -> some View {
        VStack(spacing: 0) {
            AnkerPhoneHeader(showsBack: showsBack) {
                AnkerHeaderButton(icon: .search, label: "Suchen") { showingSearch = true }
                if cloudSyncStatus.phase == .syncing || cloudSyncStatus.phase == .issue || cloudSyncStatus.isShowingManualSync {
                    CloudSyncStatusBadge(status: cloudSyncStatus)
                        .frame(width: 44, height: 44)
                }
                AnkerHeaderButton(icon: .settings, label: "Einstellungen öffnen") { showingSettings = true }
            }
            // Der normale Speicherzustand steht in den Einstellungen; nur laufende Arbeit
            // und Probleme beanspruchen Platz in der Kopfzeile.
            if cloudSyncStatus.isShowingManualSync || cloudSyncStatus.phase == .issue {
                CloudSyncStatusRow(status: cloudSyncStatus)
                    .padding(.horizontal, AnkerSpacing.screenPadding)
                    .padding(.bottom, AnkerSpacing.s2)
            }
        }
        .background(AnkerColor.ground)
    }
#endif

    // MARK: - Mac und iPad

    /// Mac und iPad: einklappbare Seitenleiste mit den Wochen, rechts der Inhalt.
    ///
    /// Die Leiste ist der Ort für die Zeit — Wochen ansehen und Aufgaben in eine andere Woche
    /// ziehen. Ist sie eingeklappt, übernimmt der Schrittschalter im Kopf; beide zugleich gibt
    /// es nicht, damit es bei genau einem Zeitnavigator bleibt.
    private var windowContent: some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            BlattSidebar(
                selectedWeekStart: navigation.weekStart,
                now: now,
                onSelectWeek: { monday in
                    navigation.moveToPlannedDate(monday)
                },
                onToday: {
                    navigation.moveToPlannedDate(now)
                }
            )
            .navigationSplitViewColumnWidth(min: 220, ideal: 240, max: 320)
#if os(macOS)
            .toolbar(removing: .sidebarToggle)
#endif
        } detail: {
            NavigationStack(path: pushedPath) {
                VStack(spacing: 0) {
                    windowHeader
#if os(iOS)
                    AnkerRule(weight: .row)
#endif
                    topLevel
                }
                .background(AnkerColor.ground)
                .navigationDestination(for: AppDestination.self) { destination in
                    detail(destination)
                        .safeAreaInset(edge: .top, spacing: 0) { BlattBackBar() }
                        .background(AnkerColor.ground)
#if os(iOS)
                        .toolbar(.hidden, for: .navigationBar)
#endif
                }
#if os(iOS)
                .toolbar(.hidden, for: .navigationBar)
#endif
            }
        }
        .navigationSplitViewStyle(.balanced)
#if os(macOS)
        // Darunter wird das Raster unlesbar und die Leiste verliert ihre Beschriftung.
        .frame(minWidth: 960, minHeight: 620)
#endif
    }

    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { isSidebarVisible ? .all : .detailOnly },
            set: { visibility in
                let isVisible = visibility != .detailOnly
                guard isSidebarVisible != isVisible else { return }
                isSidebarVisible = isVisible
            }
        )
    }

    private func toggleSidebar() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { isSidebarVisible.toggle() }
    }

    @ViewBuilder
    private var windowHeader: some View {
#if os(macOS)
        macWindowHeader
#else
        tabletWindowHeader
#endif
    }

#if os(macOS)
    /// Freie Bereichs-Tabs und eine gemeinsame weiße Fläche mit dem Wochenblatt.
    /// Der ganze Kopf wird gemessen, damit auch Datum und Wochenschalter bei der
    /// Mindestfensterbreite Platz behalten — nicht nur die rechte Aktionsgruppe.
    private var macWindowHeader: some View {
        ViewThatFits(in: .horizontal) {
            macHeaderRow(compactNavigation: false, compactReview: false)
            macHeaderRow(compactNavigation: false, compactReview: true)
            macHeaderRow(compactNavigation: true, compactReview: true)

            VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                if navigation.topLevel == .week {
                    macWeekContext
                }
                macHeaderActions(compactNavigation: true, compactReview: true)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, AnkerSpacing.screenPadding)
        // Bei verborgener Seitenleiste liegen die Ampelknöpfe über dem Fensterkopf.
        .padding(.leading, isSidebarVisible ? 0 : AnkerSpacing.s6 + AnkerSpacing.s5)
        .padding(.vertical, AnkerSpacing.s3)
        .frame(minHeight: 60)
        .background(AnkerColor.card)
    }

    private func macHeaderRow(compactNavigation: Bool, compactReview: Bool) -> some View {
        HStack(spacing: AnkerSpacing.s2) {
            if navigation.topLevel == .week {
                macWeekContext
            }
            Spacer(minLength: AnkerSpacing.s2)
            macHeaderActions(compactNavigation: compactNavigation, compactReview: compactReview)
        }
    }

    private var macWeekContext: some View {
        let interval = AnkerCalendar.weekInterval(containing: navigation.weekStart)
        let isCurrent = AnkerCalendar.weekKey(containing: now) == AnkerCalendar.weekKey(containing: navigation.weekStart)
        return HStack(spacing: AnkerSpacing.s3) {
            VStack(alignment: .leading, spacing: AnkerSpacing.s0) {
                Text(verbatim: AnkerDateFormat.calendarWeek(interval.isoWeek))
                    .ankerType(AnkerType.title3)
                    .foregroundStyle(AnkerColor.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: AnkerDateFormat.weekSpan(monday: interval.monday, sunday: interval.sunday))
                    .ankerType(AnkerType.meta)
                    .foregroundStyle(AnkerColor.inkSecond)
            }
            if !isSidebarVisible {
                WeekStepper(
                    onPrevious: { navigation.moveWeek(by: -1) },
                    onNext: { navigation.moveWeek(by: 1) },
                    onToday: { navigation.moveToPlannedDate(now) },
                    isCurrent: isCurrent
                )
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func macHeaderActions(compactNavigation: Bool, compactReview: Bool) -> some View {
        HStack(spacing: AnkerSpacing.s1) {
            AnkerWindowNavigation(selection: topLevelSelection, compact: compactNavigation)

            if navigation.topLevel == .week {
                AnkerToolbarDivider()
                AnkerToolbarButton(icon: .review, title: "Rückblick", compact: compactReview) {
                    reviewTarget = navigation.weekStart
                }
            }

            AnkerToolbarDivider()
            // ⌘F trägt der Menübefehl „Gehe zu › Suchen“ (`AnkerCommands`).
            AnkerToolbarButton(icon: .search, title: "Suchen", compact: true) {
                showingSearch = true
            }
            if !isSidebarVisible {
                // In der offenen Seitenleiste ist derselbe Status bereits sichtbar.
                CloudSyncStatusBadge(status: cloudSyncStatus)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            AnkerToolbarButton(
                icon: .sidebar,
                title: isSidebarVisible ? "Seitenleiste ausblenden" : "Seitenleiste einblenden",
                compact: true
            ) {
                toggleSidebar()
            }
            .keyboardShortcut("s", modifiers: [.command, .control])
        }
        .fixedSize(horizontal: true, vertical: false)
    }
#else
    /// Das iPad behält seine größeren Tippflächen und die bewährte Bereichswahl.
    private var tabletWindowHeader: some View {
        let interval = AnkerCalendar.weekInterval(containing: navigation.weekStart)
        let isCurrent = AnkerCalendar.weekKey(containing: now) == AnkerCalendar.weekKey(containing: navigation.weekStart)
        return HStack(spacing: AnkerSpacing.s3) {
            BlattIconButton(icon: .sidebar, label: isSidebarVisible ? "Seitenleiste ausblenden" : "Seitenleiste einblenden") {
                toggleSidebar()
            }
            .keyboardShortcut("s", modifiers: [.command, .control])

            if navigation.topLevel == .week {
                HStack(spacing: AnkerSpacing.s3) {
                    if !isSidebarVisible {
                        WeekStepper(
                            onPrevious: { navigation.moveWeek(by: -1) },
                            onNext: { navigation.moveWeek(by: 1) },
                            onToday: { navigation.moveToPlannedDate(now) },
                            isCurrent: isCurrent
                        )
                    }
                    VStack(alignment: .leading, spacing: AnkerSpacing.s0) {
                        Text(verbatim: AnkerDateFormat.calendarWeek(interval.isoWeek))
                            .ankerType(AnkerType.title3)
                            .foregroundStyle(AnkerColor.ink)
                        Text(verbatim: AnkerDateFormat.weekSpan(monday: interval.monday, sunday: interval.sunday))
                            .ankerType(AnkerType.meta)
                            .foregroundStyle(AnkerColor.inkSecond)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }
            }

            Spacer(minLength: AnkerSpacing.s2)

            // Breit: Bereichswahl in voller Breite und „Rückblick" als Text. Eng (iPad hochkant
            // mit offener Leiste): schmalere Bereichswahl, „Rückblick" als Symbol. Nie breiter
            // als der Platz — sonst rutscht der Kopf unter die Seitenleiste.
            ViewThatFits(in: .horizontal) {
                headerActions(segmentWidth: 260, compactReview: false)
                headerActions(segmentWidth: 210, compactReview: true)
                headerActions(segmentWidth: 180, compactReview: true)
            }
        }
        .padding(.horizontal, AnkerSpacing.screenPadding)
        .padding(.vertical, AnkerSpacing.s2)
        .frame(minHeight: 60)
        .background(AnkerColor.ground)
    }

    private func headerActions(segmentWidth: CGFloat, compactReview: Bool) -> some View {
        HStack(spacing: AnkerSpacing.s2) {
            AnkerSegmented(
                options: [
                    (AppDestination.today, String(localized: "Heute")),
                    (.week, String(localized: "Woche")),
                    (.archive, String(localized: "Archiv")),
                ],
                selection: topLevelSelection,
                accessibilityLabel: String(localized: "Bereich")
            )
            .frame(width: segmentWidth)

            if navigation.topLevel == .week {
                if compactReview {
                    BlattIconButton(icon: .checkCircle, label: "Rückblick") { reviewTarget = navigation.weekStart }
                } else {
                    Button("Rückblick") { reviewTarget = navigation.weekStart }
                        .buttonStyle(AnkerButtonStyle.quiet)
                        .fixedSize()
                }
            }

            // ⌘F trägt der Menübefehl „Gehe zu › Suchen" (`AnkerCommands`).
            BlattIconButton(icon: .search, label: "Suchen") { showingSearch = true }
            CloudSyncStatusBadge(status: cloudSyncStatus)
                .frame(width: 40, height: 40)
#if os(iOS)
            BlattIconButton(icon: .settings, label: "Einstellungen öffnen") { showingSettings = true }
#endif
        }
        .fixedSize()
    }
#endif

    // MARK: - Inhalt

    @ViewBuilder
    private var topLevel: some View {
        switch navigation.topLevel {
        case .week:
            WeekScreen(
                weekStart: navigation.weekStart,
                now: now,
                onPreviousWeek: { navigation.moveWeek(by: -1) },
                onNextWeek: { navigation.moveWeek(by: 1) },
                onToday: { navigation.moveToPlannedDate(now) },
                onOpenAnchor: { navigation.select(.goal($0.id)) },
                onOpenDay: { navigation.openDay(on: $0) },
                onStartWeek: { weekStartTarget = navigation.weekStart },
                onReview: { reviewTarget = navigation.weekStart },
                showsNavigation: !isWide
            )
        case .archive, .year, .review:
            ArchiveScreen { monday in
                navigation.moveToPlannedDate(monday)
            }
        default:
            TodayScreen(
                now: now,
                onOpenAnchor: { navigation.select(.goal($0.id)) },
                onStartWeek: { weekStartTarget = AnkerCalendar.weekInterval(containing: now).monday },
                onOpenWeek: { navigation.moveToPlannedDate(now) },
                onReview: { monday in reviewTarget = monday }
            )
        }
    }

    @ViewBuilder
    private func detail(_ destination: AppDestination) -> some View {
        switch destination {
        case .goal(let id):
            if let goal = weeks.lazy.flatMap(\.goalList).first(where: { $0.id == id }) {
                AnchorScreen(goal: goal, now: now)
            } else {
                BlattEmptyNote(text: String(localized: "Dieser Anker ist nicht mehr da — vielleicht auf einem anderen Gerät gelöscht."))
                    .padding(AnkerSpacing.screenPadding)
            }
        case .day:
            dayDetail
        default:
            topLevel
        }
    }

    /// Das Tagesdetail rendert mit dem Datum allein. Woche und Tag entstehen erst, wenn darin
    /// etwas geschrieben wird — nicht beim Öffnen, Wiederherstellen oder über `anchorit://day/…`.
    private var dayDetail: some View {
        DayDetailView(
            date: navigation.dayDate,
            now: now,
            onSelectGoal: { navigation.select(.goal($0.id)) }
        )
    }

    // MARK: - Bindungen

    /// Auch Menübefehle lesen und ändern denselben Wert. Identische Rückmeldungen der
    /// Navigation dürfen keinen weiteren Zustandswechsel während der Darstellung auslösen.
    private var navigationBinding: Binding<AnkerNavigationState> {
        Binding(
            get: { navigation },
            set: { target in
                guard navigation != target else { return }
                navigation = target
            }
        )
    }

    private var pushedPath: Binding<[AppDestination]> {
        Binding(
            get: { navigation.isPushed ? [navigation.destination] : [] },
            set: { path in
                let destination = path.last ?? navigation.topLevel
                guard destination != navigation.destination else { return }
                navigation.select(destination)
            }
        )
    }

    private var topLevelSelection: Binding<AppDestination> {
        Binding(
            get: {
                switch navigation.topLevel {
                case .year, .review: .archive
                default: navigation.topLevel
                }
            },
            set: { destination in
                var target = navigation
                target.select(destination)
                navigationBinding.wrappedValue = target
            }
        )
    }

    private var currentWeekTitle: String {
        let interval = AnkerCalendar.weekInterval(containing: now)
        return AnkerDateFormat.weekSpan(monday: interval.monday, sunday: interval.sunday)
    }

    // MARK: - Aktionen

    private func open(_ result: AnkerSearch.Result) {
        // Der gemeinte Tag — mit dem Rohdatum öffnete die Suche westlich der anlegenden Zone die Vorwoche.
        let dayDate = result.dayID.flatMap { WeekPlanning.day(withID: $0, in: weeks) }.map { AnkerCalendar.nominalDate(of: $0) }
        navigation.open(result, dayDate: dayDate)
    }

    private func skipOnboarding() {
        hasCompletedOnboarding = true
        onboardingVersion = requiredOnboardingVersion
        navigation.moveToToday()
    }

    private func completeOnboarding(with titles: [String]) {
        guard !WeekPlanning.hasContent(in: weeks, modelContext: modelContext) else {
            skipOnboarding()
            return
        }
        let week = TaskActions.ensureWeek(containing: Date(), weeks: weeks, modelContext: modelContext)
        WeekPlanning.createOnboardingAnchors(titles, in: week, modelContext: modelContext)
        hasCompletedOnboarding = true
        onboardingVersion = requiredOnboardingVersion
        navigation.moveToToday()
        modelContext.saveChanges()
    }

    private func restoreNavigationIfPossible() {
        guard !restoredNavigation else { return }
        defer { restoredNavigation = true }
#if DEBUG
        if UITestMode.isActive {
            // `-AnchoritTab week` — Startbereich für Bildschirmfotos und UI-Tests. Startargumente
            // landen in der Argument-Domain der Defaults; gelesen wird nur, nichts geschrieben.
            switch UserDefaults.standard.string(forKey: "AnchoritTab") {
            case "week": navigation.select(.week)
            case "archive": navigation.select(.archive)
            case "review":
                navigation.select(.week)
                reviewTarget = navigation.weekStart
            case "settings":
                showingSettings = true
            case "setzen":
                navigation.select(.week)
                weekStartTarget = navigation.weekStart
            default: break
            }
            return
        }
#endif
        let mode = StartupViewMode(rawValue: startupViewRaw) ?? .lastView
        guard let initial = mode.initialNavigation(storedNavigation: storedNavigation, now: now),
              initial != navigation else { return }
        navigation = initial
    }
}

/// `sheet(item:)` braucht `Identifiable`.
private struct IdentifiedDate: Identifiable {
    let date: Date
    var id: TimeInterval { date.timeIntervalSince1970 }
}
