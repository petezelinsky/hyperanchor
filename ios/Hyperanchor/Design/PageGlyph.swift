import SwiftUI

/// The pages' signs, one family on one grid (the web's sidebar icons): a 1.5 line with round ends on a 20-point square.
/// Tasks is the app's checkbox; Goals a ring with its centre; Roadmap a navigator's arrow, the one that is you on the
/// road; Analytics a line going up on its axes; Agent Claude's spark beside a goal's ring.
struct PageGlyph: View {
    enum Kind: Hashable {
        case tasks, goals, roadmap, analytics, agent
    }

    let kind: Kind
    var size: CGFloat = 18

    init(_ kind: Kind, size: CGFloat = 18) {
        self.kind = kind
        self.size = size
    }

    init(page: Router.Page, size: CGFloat = 18) {
        switch page {
        case .tasks: kind = .tasks
        case .goals: kind = .goals
        case .roadmap: kind = .roadmap
        case .analytics: kind = .analytics
        case .agent: kind = .agent
        }
        self.size = size
    }

    var body: some View {
        Canvas { context, canvas in
            let k = canvas.width / 20
            let stroke = StrokeStyle(lineWidth: 1.5 * k, lineCap: .round, lineJoin: .round)
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
            func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: (cx - r) * k, y: (cy - r) * k, width: 2 * r * k, height: 2 * r * k))
            }
            let ink = GraphicsContext.Shading.foreground
            switch kind {
            case .tasks:
                context.stroke(Path(roundedRect: CGRect(x: 3.5 * k, y: 3.5 * k, width: 13 * k, height: 13 * k), cornerRadius: 3.6 * k), with: ink, style: stroke)
                var tick = Path()
                tick.move(to: p(7, 10.2)); tick.addLine(to: p(9.1, 12.3)); tick.addLine(to: p(13.2, 8))
                context.stroke(tick, with: ink, style: stroke)
            case .goals:
                context.stroke(circle(10, 10, 6.75), with: ink, style: stroke)
                context.fill(circle(10, 10, 2), with: ink)
            case .roadmap:
                var arrow = Path()
                arrow.move(to: p(10, 3.25)); arrow.addLine(to: p(15.9, 16.2)); arrow.addLine(to: p(10, 13.35)); arrow.addLine(to: p(4.1, 16.2))
                arrow.closeSubpath()
                context.stroke(arrow, with: ink, style: stroke)
            case .analytics:
                var axes = Path()
                axes.move(to: p(3.5, 3.5)); axes.addLine(to: p(3.5, 16.5)); axes.addLine(to: p(16.5, 16.5))
                context.stroke(axes, with: ink, style: stroke)
                var line = Path()
                line.move(to: p(6.75, 12.25)); line.addLine(to: p(9.75, 8.75)); line.addLine(to: p(12.25, 11)); line.addLine(to: p(16.25, 6))
                context.stroke(line, with: ink, style: stroke)
            case .agent:
                var spark = Path()
                spark.move(to: p(9, 3.25))
                spark.addCurve(to: p(14.5, 8.75), control1: p(9.45, 6.95), control2: p(10.8, 8.3))
                spark.addCurve(to: p(9, 14.25), control1: p(10.8, 9.2), control2: p(9.45, 10.55))
                spark.addCurve(to: p(3.5, 8.75), control1: p(8.55, 10.55), control2: p(7.2, 9.2))
                spark.addCurve(to: p(9, 3.25), control1: p(7.2, 8.3), control2: p(8.55, 6.95))
                spark.closeSubpath()
                context.stroke(spark, with: ink, style: stroke)
                context.stroke(circle(15.25, 15.25, 1.75), with: ink, style: stroke)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
