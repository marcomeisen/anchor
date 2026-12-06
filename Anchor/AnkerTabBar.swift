import SwiftUI

/// Drei feste Ziele mit Icon und Beschriftung. Die neutrale Auswahlfläche gehört zur
/// Navigation; das Blau bleibt für heute und erledigte Aufgaben reserviert.
struct AnkerTabBar: View {
    @Binding var selection: AppDestination

    var body: some View {
        HStack(spacing: AnkerSpacing.s2) {
            tab(.today, title: "Heute", icon: .today)
            tab(.week, title: "Woche", icon: .week)
            tab(.archive, title: "Archiv", icon: .archive)
        }
        .padding(.horizontal, AnkerSpacing.s4)
        .padding(.top, AnkerSpacing.s2)
        .padding(.bottom, AnkerSpacing.s1)
        .background(AnkerColor.ground)
        .accessibilityElement(children: .contain)
    }

    private func isSelected(_ destination: AppDestination) -> Bool {
        switch (selection, destination) {
        case (.year, .archive), (.review, .archive): true
        default: selection == destination
        }
    }

    private func tab(_ destination: AppDestination, title: LocalizedStringKey, icon: AnkerIcon) -> some View {
        let isOn = isSelected(destination)
        return Button {
            selection = destination
        } label: {
            VStack(spacing: AnkerSpacing.s1) {
                Image(icon)
                    .ankerIcon(AnkerIconSize.m)
                    .accessibilityHidden(true)
                Text(title)
                    .ankerType(AnkerType.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(isOn ? AnkerColor.ink : AnkerColor.inkSecond)
            .padding(.vertical, AnkerSpacing.s2)
            .frame(maxWidth: .infinity, minHeight: 52)
            .ankerControl(fill: isOn ? AnkerColor.card : Color.clear, stroke: nil)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}
