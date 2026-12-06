import SwiftUI

#if os(macOS)
/// Die Bereiche im Mac-Entwurf sind einzelne Tabs. Nur die aktive Auswahl trägt eine
/// Fläche; eine gemeinsame Segmentschiene gehört allein zur Darstellung der Woche.
struct AnkerWindowNavigation: View {
    @Binding var selection: AppDestination
    var compact = false

    var body: some View {
        HStack(spacing: AnkerSpacing.s1) {
            tab(.today, title: "Heute", icon: .today, identifier: "today")
            tab(.week, title: "Woche", icon: .week, identifier: "week")
            tab(.archive, title: "Archiv", icon: .archive, identifier: "archive")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Bereich")
    }

    private func tab(
        _ destination: AppDestination,
        title: LocalizedStringKey,
        icon: AnkerIcon,
        identifier: String
    ) -> some View {
        let isSelected = selection == destination
        return AnkerToolbarButton(icon: icon, title: title, compact: compact, isSelected: isSelected) {
            selection = destination
        }
        .accessibilityIdentifier("window.tab.\(identifier)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Gleich hohe Icon-/Text-Aktionen mit sichtbarer Auswahl und zurückhaltendem Hover.
/// Kompakt entfällt nur die sichtbare Beschriftung; VoiceOver und Hilfe behalten den Titel.
struct AnkerToolbarButton: View {
    let icon: AnkerIcon
    let title: LocalizedStringKey
    var compact = false
    var isSelected = false
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: AnkerSpacing.s1h) {
                Image(icon)
                    .ankerIcon(AnkerIconSize.s)
                    .accessibilityHidden(true)
                if !compact {
                    Text(title)
                        .ankerType(isSelected ? AnkerType.metaStrong : AnkerType.meta)
                        .lineLimit(1)
                }
            }
            .foregroundStyle(AnkerColor.ink)
            .padding(.horizontal, compact ? AnkerSpacing.s2 : AnkerSpacing.s3)
            .frame(minWidth: 36, minHeight: 36)
            .ankerControl(fill: isSelected || isHovering ? AnkerColor.surface : Color.clear, stroke: nil)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .onHover { isHovering = $0 }
        .accessibilityLabel(title)
        .help(title)
    }
}

/// Die feinen Trenner gliedern Bereichswahl, Rückblick und globale Werkzeuge.
struct AnkerToolbarDivider: View {
    var body: some View {
        AnkerRule(axis: .vertical, weight: .row)
            .frame(height: 18)
            .padding(.horizontal, AnkerSpacing.s1)
    }
}
#endif
