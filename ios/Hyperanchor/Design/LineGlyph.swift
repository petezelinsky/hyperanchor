import SwiftUI

/// Signs drawn as the web draws them (`src/components/icons.tsx`, on its 16-unit grid) where the system's own symbol is
/// busier: the sidebar — a frame with its divider, no rows inside (`SidebarIcon`) — and the calendar — a page with its
/// header line and two rings, no grid of days (`CalendarIcon`). The line is the caller's, so the sign sits with the
/// symbols beside it (`Icon.tileLine` in plain tiles, `Icon.barLine` in glass).
struct LineGlyph: View {
    enum Kind { case sidebarLeading, sidebarTrailing, calendar, pencil }

    let kind: Kind
    var size: CGFloat = 17
    var line: CGFloat = Icon.tileLine

    init(_ kind: Kind, size: CGFloat = 17, line: CGFloat = Icon.tileLine) {
        self.kind = kind
        self.size = size
        self.line = line
    }

    var body: some View {
        Canvas { context, canvas in
            let k = canvas.width / 16
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
                Path(roundedRect: CGRect(x: x * k, y: y * k, width: w * k, height: h * k), cornerRadius: r * k)
            }
            var path = Path()
            switch kind {
            case .sidebarLeading, .sidebarTrailing:
                path.addPath(rect(2, 2.5, 12, 11, 2.4))
                let x: CGFloat = kind == .sidebarLeading ? 6.2 : 9.8
                path.move(to: p(x, 2.5))
                path.addLine(to: p(x, 13.5))
            case .pencil:
                // Standing on its point, up to the right.
                path.move(to: p(9.1, 4.3))
                path.addLine(to: p(3.4, 10))
                path.addLine(to: p(2.3, 13.7))
                path.addLine(to: p(6, 12.6))
                path.addLine(to: p(12.8, 5.8))
                path.addArc(tangent1End: p(14.1, 4.5), tangent2End: p(12.8, 3.2), radius: 1.5 * k)
                path.addLine(to: p(12.8, 3.2))
                path.addArc(tangent1End: p(11.5, 1.9), tangent2End: p(10.2, 3.2), radius: 1.5 * k)
                path.closeSubpath()
            case .calendar:
                path.addPath(rect(2.3, 3.2, 11.4, 10.6, 2.2))
                path.move(to: p(2.3, 6.6))
                path.addLine(to: p(13.7, 6.6))
                for x in [5.4, 10.6] {
                    path.move(to: p(x, 1.9))
                    path.addLine(to: p(x, 4.5))
                }
            }
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
