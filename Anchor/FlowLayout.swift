import SwiftUI

struct FlowLayout: Layout {
    var spacing: CGFloat = AnkerSpacing.s2

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = availableWidth(proposal: proposal, subviews: subviews)
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let size = measuredSize(of: subview, fitting: maxWidth)
            if currentX > 0, currentX + size.width > maxWidth {
                currentX = 0
                currentY += lineHeight + spacing
                lineHeight = 0
            }
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }

        return CGSize(width: maxWidth, height: currentY + lineHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            // Dieselbe begrenzte Messung wie in sizeThatFits: ein langer Aufgabentitel
            // darf innerhalb einer Zeile umbrechen, statt über den Bildschirm zu laufen.
            let size = measuredSize(of: subview, fitting: bounds.width)
            if currentX > bounds.minX, currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += lineHeight + spacing
                lineHeight = 0
            }

            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: nil)
            )
            currentX += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
    }

    private func measuredSize(of subview: LayoutSubview, fitting width: CGFloat) -> CGSize {
        subview.sizeThatFits(ProposedViewSize(width: max(0, width), height: nil))
    }

    /// Ohne Breitenvorgabe ist die ideale Größe eine einzige Zeile. SwiftUI fragt diese
    /// beim Messen ab; eine fehlende Vorgabe darf deshalb nicht als Nullbreite gelten.
    private func availableWidth(proposal: ProposedViewSize, subviews: Subviews) -> CGFloat {
        if let width = proposal.width, width.isFinite { return max(0, width) }
        let content = subviews.reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.unspecified).width }
        let gaps = CGFloat(max(0, subviews.count - 1)) * spacing
        return content + gaps
    }
}
