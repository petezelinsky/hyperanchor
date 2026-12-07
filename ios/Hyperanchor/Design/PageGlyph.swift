import SwiftUI

/// The pages' signs, one family on one grid (the web's sidebar icons): a 1.5 line with round ends on a 20-point square.
/// Tasks is the app's checkbox; Goals a ring with its centre; Roadmap the way from where you are, a dot, to a goal, a
/// ring; Analytics a line going up on its axes; Agent Claude's spark beside a goal's ring.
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
                context.fill(circle(5.5, 15.9, 1.75), with: ink)
                var way = Path()
                way.move(to: p(5.5, 13.85))
                way.addLine(to: p(5.5, 12.5))
                way.addCurve(to: p(10, 9), control1: p(5.5, 10.2), control2: p(7.2, 9))
                way.addCurve(to: p(14.5, 5.95), control1: p(12.8, 9), control2: p(14.5, 7.8))
                context.stroke(way, with: ink, style: stroke)
                context.stroke(circle(14.5, 4.1, 1.85), with: ink, style: stroke)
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

/// What the Agent will do, in a small card: shown beside its row in the sidebar (iPad) and under it in the side panel
/// (iPhone). It isn't a page yet.
struct AgentSoonCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                PageGlyph(.agent, size: 18)
                    .foregroundStyle(.ink)
                Text("Agent")
                    .font(.token(Tokens.Typography.callout, weight: .semibold))
                    .foregroundStyle(.ink)
                SoonTag()
            }
            Text("Claude takes on the tasks it can do for you: it drafts the reply, books the time, follows up. It asks you before anything goes out.")
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            VStack(spacing: 0) {
                example("Reply to Marta", "Draft ready")
                Rectangle().fill(.line).frame(height: 1)
                example("Book the dentist", Self.tuesdayAtTen)
            }
            .overlay(alignment: .top) { Rectangle().fill(.line).frame(height: 1) }
            .padding(.top, 10)
            .accessibilityLabel("For example")
        }
        .accessibilityElement(children: .combine)
    }

    /// A Tuesday at ten, as the web writes it ("Tue, 10:00 AM"): when the agent booked the dentist, in the example.
    private static let tuesdayAtTen: String = {
        let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 1, day: 6, hour: 10)) ?? .now
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US"))
        return date.formatted(style.weekday(.abbreviated)) + ", " + date.formatted(style.hour().minute())
    }()

    private func example(_ title: String, _ note: String) -> some View {
        HStack(spacing: 12) {
            Text(title).foregroundStyle(.ink).lineLimit(1)
            Spacer(minLength: 8)
            Text(note).foregroundStyle(.ink3)
        }
        .font(.token(Tokens.Typography.footnote))
        .frame(minHeight: 30)
    }
}
