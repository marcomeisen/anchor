import SwiftUI

// Die Rahmung des iPhones verwendet dieselben flachen Flächen und Lucide-Icons wie der
// Inhalt. Der Bildschirm trägt seinen Titel selbst; hier bleiben die globalen Aktionen
// und ein verlässlicher Weg zurück. Der Mac verwendet für Blätter seine Systemwerkzeugleiste.

#if os(iOS)

/// Ein optisch leichter Aktionsknopf mit unverändert großer Tippfläche.
struct AnkerHeaderButton: View {
    let icon: AnkerIcon
    let label: LocalizedStringKey
    var isDisabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(icon)
                .ankerIcon(AnkerIconSize.s)
                .foregroundStyle(isDisabled ? AnkerColor.inkTertiary : AnkerColor.ink)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(label)
    }
}

/// Die kompakte Aktionszeile über dem Seitentitel, ohne zusätzliche Kante.
struct AnkerPhoneHeader<Actions: View>: View {
    /// Gesetzt, sobald eine Detailansicht auf dem Stapel liegt.
    ///
    /// Ohne die Systemleiste gibt es sonst **keinen** Weg zurueck: `GoalDetailView` hat keine
    /// eigene Schliessen-Schaltflaeche und haette als Sackgasse geendet. Die Wischgeste allein
    /// zaehlt nicht — sie ist unsichtbar.
    var showsBack = false
    @ViewBuilder let actions: () -> Actions

    /// Ueber die Umgebung, **nicht** ueber eine hereingereichte Closure.
    ///
    /// Der Baustein von `navigationDestination` ist escapend: er faengt eine Momentaufnahme der
    /// Wurzelansicht ein, und ein `navigation.popToTopLevel()` darin schreibt in diese Kopie
    /// statt in den lebenden Zustand — der Knopf tat sichtbar nichts. `dismiss` geht an den
    /// Stapel selbst; die Wegnahme laeuft dann durch dieselbe Bindung wie jede andere.
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        HStack(spacing: AnkerSpacing.s1) {
            if showsBack {
                AnkerHeaderButton(icon: .chevronLeft, label: "Zurück") { dismiss() }
            }
            Spacer(minLength: 0)
            actions()
        }
        .padding(.horizontal, AnkerSpacing.s4)
        .background(AnkerColor.ground)
    }
}

/// Titel und Aktionen eines Blatts. Wenn die Breite reicht, stehen sie in einer Zeile;
/// lange Übersetzungen und große Schrift erhalten eine zweite Zeile statt gekürzt zu werden.
struct AnkerSheetHeader: View {
    let title: LocalizedStringKey
    var cancel: AnkerSheetAction?
    var confirm: AnkerSheetAction?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AnkerSpacing.s3) {
                heading.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: AnkerSpacing.s3)
                actions.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: AnkerSpacing.s2) {
                heading
                actions
            }
        }
        .padding(.horizontal, AnkerSpacing.screenPadding)
        .padding(.vertical, AnkerSpacing.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AnkerColor.ground)
        .ankerEdge(.bottom, color: AnkerColor.cardDivider)
    }

    private var heading: some View {
        Text(title)
            .ankerType(AnkerType.headline)
            .foregroundStyle(AnkerColor.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var actions: some View {
        HStack(spacing: AnkerSpacing.s2) {
            if let cancel {
                Button(cancel.title, action: cancel.perform)
                    .buttonStyle(AnkerButtonStyle.quiet)
                    .frame(minHeight: 44)
            }
            Spacer(minLength: AnkerSpacing.s2)
            if let confirm {
                Button(confirm.title, action: confirm.perform)
                    .buttonStyle(AnkerButtonStyle.primary)
                    .frame(minHeight: 44)
                    .disabled(confirm.isDisabled)
                    .opacity(confirm.isDisabled ? 0.45 : 1)
            }
        }
    }
}

#endif

/// Eine Aktion in der Kopfzeile eines Blatts. Plattformneutral, damit die Aufrufstelle keine
/// Fallunterscheidung braucht.
struct AnkerSheetAction {
    let title: LocalizedStringKey
    var isDisabled = false
    let perform: () -> Void

    init(_ title: LocalizedStringKey, isDisabled: Bool = false, perform: @escaping () -> Void) {
        self.title = title
        self.isDisabled = isDisabled
        self.perform = perform
    }
}

extension View {
    /// Die Rahmung eines Blatts — **eine** Aufrufstelle je Blatt, die Plattformweiche steckt hier.
    ///
    /// Auf dem iPhone ersetzt sie die Systemleiste durch `AnkerSheetHeader`; auf dem Mac bleibt
    /// alles beim System. Wer das später auch auf dem Mac umstellen will, ändert diese Funktion
    /// und keine Aufrufstelle.
    @ViewBuilder
    func ankerSheetChrome(
        _ title: LocalizedStringKey,
        cancel: AnkerSheetAction? = nil,
        confirm: AnkerSheetAction? = nil
    ) -> some View {
#if os(iOS)
        self
            .safeAreaInset(edge: .top, spacing: 0) {
                AnkerSheetHeader(title: title, cancel: cancel, confirm: confirm)
            }
            .toolbar(.hidden, for: .navigationBar)
#else
        self
            .navigationTitle(title)
            .toolbar {
                if let cancel {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(cancel.title, action: cancel.perform)
                    }
                }
                if let confirm {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(confirm.title, action: confirm.perform)
                            .disabled(confirm.isDisabled)
                    }
                }
            }
#endif
    }
}
