import SwiftUI

/// The pages' signs, drawn as the web draws them in its sidebar (`NavTasksIcon`, `NavGoalsIcon`, `NavRoadmapIcon`,
/// `NavAnalyticsIcon` in icons.tsx): on a 20-unit grid shown at 18 points, one line of 1.5 units with round ends, so the
/// four read as one row of signs. Tasks: a box with a tick. Goals: a ring with its centre. Roadmap: where you are (the
/// dot), the way, and a goal ahead (the ring). Analytics: two axes and a line going up.
struct PageIcon: View {
    let page: Router.Page
    var size: CGFloat = 18

    var body: some View {
        ZStack {
            PageGlyph(page: page, part: .line)
                .stroke(style: StrokeStyle(lineWidth: 1.5 * size / 20, lineCap: .round, lineJoin: .round))
            PageGlyph(page: page, part: .dots)
                .fill()
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// One sign's lines, or its filled dots.
private struct PageGlyph: Shape {
    enum Part { case line, dots }
    let page: Router.Page
    let part: Part

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 20
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGRect {
            CGRect(x: rect.minX + (x - r) * s, y: rect.minY + (y - r) * s, width: 2 * r * s, height: 2 * r * s)
        }
        var path = Path()
        switch (page, part) {
        case (.tasks, .line):
            path.addRoundedRect(in: CGRect(x: rect.minX + 3.5 * s, y: rect.minY + 3.5 * s, width: 13 * s, height: 13 * s),
                                cornerSize: CGSize(width: 3.6 * s, height: 3.6 * s), style: .circular)
            path.move(to: p(7, 10.2))
            path.addLine(to: p(9.1, 12.3))
            path.addLine(to: p(13.2, 8))
        case (.goals, .line):
            path.addEllipse(in: circle(10, 10, 6.75))
        case (.goals, .dots):
            path.addEllipse(in: circle(10, 10, 2))
        case (.roadmap, .line):
            path.move(to: p(5.5, 13.85))
            path.addLine(to: p(5.5, 12.5))
            path.addCurve(to: p(10, 9), control1: p(5.5, 10.2), control2: p(7.2, 9))
            path.addCurve(to: p(14.5, 5.95), control1: p(12.8, 9), control2: p(14.5, 7.8))
            path.addEllipse(in: circle(14.5, 4.1, 1.85))
        case (.roadmap, .dots):
            path.addEllipse(in: circle(5.5, 15.9, 1.75))
        case (.analytics, .line):
            path.move(to: p(3.5, 3.5))
            path.addLine(to: p(3.5, 16.5))
            path.addLine(to: p(16.5, 16.5))
            path.move(to: p(6.75, 12.25))
            path.addLine(to: p(9.75, 8.75))
            path.addLine(to: p(12.25, 11))
            path.addLine(to: p(16.25, 6))
        case (.tasks, .dots), (.analytics, .dots):
            break
        }
        return path
    }
}
