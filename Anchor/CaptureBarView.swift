import SwiftData
import SwiftUI

/// Die Erfassungszeile: tippen, Enter, fertig.
///
/// `Angebot prüfen #2 mi` — Anker und Wochentag als Kürzel, vor oder hinter dem Titel
/// (`mi #2 Angebot prüfen` meint dasselbe).
/// Statt des Wochentags geht auch ein Datum: `morgen`, `in 3 Tagen`, `24.11.` — es darf in eine
/// andere Woche zeigen, dann entfällt der Anker, und die Hinweiszeile sagt das.
/// Darunter steht der **aufgelöste** Stand, also wo die Aufgabe ohne weitere Angabe landet.
///
/// Die Woche darf fehlen: sie entsteht erst beim Sichern. Vorher legte schon das Anzeigen eine
/// Woche an — auf einem neuen Gerät vor dem iCloud-Import, also als Duplikat.
struct CaptureBar: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Week.monday) private var weeks: [Week]

    let week: Week?
    let weekStart: Date
    let fallbackDate: Date
    var placeholder = String(localized: "Aufgabe hinzufügen …")
    var onCommitted: (AnkerTask) -> Void = { _ in }

    @State private var raw = ""
    @State private var showsOptions = false
    @FocusState private var isFocused: Bool

    private var input: CaptureInput {
        CaptureSyntax.parse(raw)
    }

    private var anchors: [Goal] {
        week.map { GoalOrdering.anchors(in: $0) } ?? []
    }

    private var resolvedTarget: CaptureTarget {
        CaptureSyntax.resolve(input, weekStart: weekStart, fallbackDate: fallbackDate)
    }

    private var target: CaptureTarget? {
        guard !raw.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return CaptureSyntax.resolve(input, weekStart: weekStart, fallbackDate: fallbackDate)
    }

    /// Auch die leere Zeile erklärt die weiterhin verfügbare Tastatursyntax.
    /// Sobald Text eingegeben wird, zeigt derselbe Platz das aufgelöste Ziel.
    private var hint: String {
        let count = week.map { GoalOrdering.anchors(in: $0).count } ?? 0
        return CaptureSyntax.hint(raw: raw, target: target, anchorCount: count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: AnkerSpacing.s1) {
            HStack(spacing: AnkerSpacing.s2) {
                TextField(placeholder, text: $raw)
                    .textFieldStyle(.plain)
                    .ankerType(AnkerType.body)
                    .foregroundStyle(AnkerColor.ink)
                    .focused($isFocused)
                    .onChange(of: isFocused) { _, focused in
                        if focused { showsOptions = true }
                    }
                    .onSubmit(commit)
                    .submitLabel(.done)
                    .accessibilityLabel("Aufgabe erfassen")
                    .accessibilityHint(CaptureSyntax.syntaxHelp)
                    .accessibilityIdentifier("captureBar.field")

                Button(action: commit) {
                    Image(.add)
                        .ankerIcon(AnkerIconSize.m)
                        .foregroundStyle(AnkerColor.onInk)
                        .frame(width: 38, height: 38)
                        .background(AnkerColor.ink, in: RoundedRectangle(cornerRadius: AnkerRadius.inlineButton, style: .continuous))
                        .ankerTapTarget(38)
                }
                .buttonStyle(.plain)
                .disabled(input.isEmpty)
                .opacity(input.isEmpty ? 0.4 : 1)
                .accessibilityLabel("Aufgabe anlegen")
                .accessibilityIdentifier("captureBar.commit")
                .keyboardShortcut(.return, modifiers: .command)
            }
            .padding(.leading, AnkerSpacing.s4)
            .padding(.trailing, AnkerSpacing.s1)
            .frame(minHeight: 50)
            .ankerField(radius: AnkerRadius.bar)

            if showsOptions {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: AnkerSpacing.s2) {
                        anchorMenu
                        dayMenu
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: AnkerSpacing.s1) {
                        anchorMenu
                        dayMenu
                    }
                }
                .accessibilityElement(children: .contain)
            }

            Text(verbatim: hint)
                .ankerType(AnkerType.caption)
                .foregroundStyle(AnkerColor.inkSecond)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AnkerSpacing.s2)
                .accessibilityIdentifier("captureBar.hint")
        }
#if os(macOS)
        .onExitCommand {
            raw = ""
            showsOptions = false
            isFocused = false
        }
#endif
    }

    private var anchorMenu: some View {
        Menu {
            Button("Ohne Anker") { chooseAnchor(nil) }
            ForEach(anchors) { goal in
                if let number = week.flatMap({ GoalOrdering.anchorNumber(of: goal, in: $0) }) {
                    Button { chooseAnchor(number) } label: {
                        Text(verbatim: "\(number) · \(goal.title)")
                    }
                }
            }
        } label: {
            Label(verbatim: anchorCaption, ankerIcon: .goal)
                .ankerType(AnkerType.meta)
                .foregroundStyle(AnkerColor.inkSecond)
                .padding(.horizontal, AnkerSpacing.s2)
                .frame(minHeight: optionHeight)
                .ankerControl(fill: AnkerColor.surface, stroke: nil)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Anker wählen")
        .accessibilityValue(anchorCaption)
        .accessibilityIdentifier("captureBar.anchor")
        .disabled(input.isEmpty)
    }

    private var dayMenu: some View {
        Menu {
            ForEach(0..<7, id: \.self) { offset in
                if let date = AnkerCalendar.iso.date(byAdding: .day, value: offset, to: weekStart) {
                    Button { chooseDate(date) } label: {
                        Text(verbatim: AnkerDateFormat.weekdayShortCommaDayMonth(date))
                    }
                }
            }
        } label: {
            Label(verbatim: AnkerDateFormat.weekdayShortCommaDayMonth(resolvedTarget.date), ankerIcon: .week)
                .ankerType(AnkerType.meta)
                .foregroundStyle(AnkerColor.inkSecond)
                .padding(.horizontal, AnkerSpacing.s2)
                .frame(minHeight: optionHeight)
                .ankerControl(fill: AnkerColor.surface, stroke: nil)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Tag wählen")
        .accessibilityIdentifier("captureBar.day")
        .disabled(input.isEmpty)
    }

    private var anchorCaption: String {
        guard let number = resolvedTarget.anchorNumber else { return String(localized: "Ohne Anker") }
        return String(localized: "Anker \(number)")
    }

    private var optionHeight: CGFloat {
#if os(macOS)
        30
#else
        44
#endif
    }

    private func chooseAnchor(_ number: Int?) {
        raw = CaptureSyntax.textForMenuSelection(input, date: resolvedTarget.date, anchorNumber: number, weekStart: weekStart)
        isFocused = true
    }

    private func chooseDate(_ date: Date) {
        raw = CaptureSyntax.textForMenuSelection(input, date: date, anchorNumber: input.anchorNumber, weekStart: weekStart)
        isFocused = true
    }

    /// Der Fokus bleibt nach dem Anlegen stehen: wer eine Aufgabe erfasst, erfasst meist
    /// mehrere hintereinander.
    private func commit() {
        guard let task = TaskActions.create(
            input,
            weekStart: weekStart,
            fallbackDate: fallbackDate,
            weeks: weeks,
            modelContext: modelContext
        ) else { return }

        raw = ""
        onCommitted(task)
    }
}
