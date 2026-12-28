import SwiftUI

/// The pages' signs, one family: a list in its box, the goals' cards, the agent, a person; and in iPad's sidebar the
/// Roadmap's arrow and the bars of Analytics. In the row at iPhone's foot they are as large as the signs of the Claude app's
/// own (a box of 18 points) and drawn with the app's own line (`Icon.stroke`). Every one is closed, and where two lines meet
/// they touch. There the page on screen has the same sign full of ink.
struct TabGlyph: View {
    enum Kind: Hashable { case tasks, goals, roadmap, analytics, agent, profile }

    let kind: Kind
    var filled = false
    var size: CGFloat = Self.size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let size: CGFloat = 24

    init(_ kind: Kind, filled: Bool = false, size: CGFloat = Self.size) {
        self.kind = kind
        self.filled = filled
        self.size = size
    }

    /// In the row at iPhone's foot.
    init(page: Router.Page, filled: Bool) {
        self.init(page == .tasks ? .tasks : page == .agent ? .agent : page == .analytics ? .profile : .goals, filled: filled)
    }

    /// In iPad's sidebar, beside a page's name.
    init(line page: Router.Page) {
        self.init(page == .tasks ? .tasks : page == .agent ? .agent : page == .analytics ? .analytics : page == .roadmap ? .roadmap : .goals, size: 20)
    }

    var body: some View {
        let gives = filled && !reduceMotion
        ZStack {
            if kind == .agent {
                AgentFace(full: false, size: size).opacity(filled ? 0 : 1)
                AgentFace(full: true, size: size, blinks: filled).opacity(filled ? 1 : 0)
            } else {
                TabSign(kind: kind, full: false).fill(style: FillStyle(eoFill: true)).opacity(filled ? 0 : 1)
                TabSign(kind: kind, full: true).fill(style: FillStyle(eoFill: true)).opacity(filled ? 1 : 0)
            }
        }
        .frame(width: size, height: size)
        // Chosen, it gives a little, as a key does.
        .keyframeAnimator(initialValue: 1.0, trigger: filled) { sign, scale in
            sign.scaleEffect(gives ? scale : 1)
        } keyframes: { _ in
            CubicKeyframe(0.9, duration: 0.07)
            SpringKeyframe(1, duration: 0.42, spring: Spring(duration: 0.34, bounce: 0.36))
        }
        .accessibilityHidden(true)
    }
}

/// A sign on its grid of 24 points, as a line or full of ink. (The agent's is a face of its own: `AgentFace`.)
private struct TabSign: Shape {
    let kind: TabGlyph.Kind
    let full: Bool

    func path(in rect: CGRect) -> Path {
        let k = rect.width / 24, sign = (full ? Self.inked[kind] : Self.lined[kind]) ?? Path()
        return sign.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: k, y: k))
    }

    private static let line = Icon.stroke
    private static let kinds: [TabGlyph.Kind] = [.tasks, .goals, .roadmap, .analytics, .profile]
    private static let lined = Dictionary(uniqueKeysWithValues: kinds.map { ($0, sign($0, full: false)) })
    private static let inked = Dictionary(uniqueKeysWithValues: kinds.map { ($0, sign($0, full: true)) })

    private static func sign(_ kind: TabGlyph.Kind, full: Bool) -> Path {
        switch kind {
        case .tasks, .agent: list(full)
        case .goals: cards(full)
        case .roadmap: arrow(full)
        case .analytics: bars(full)
        case .profile: person(full)
        }
    }

    /// A shape's outline as wide as the line, inside its edge.
    private static func drawn(_ shape: Path) -> CGPath {
        shape.strokedPath(StrokeStyle(lineWidth: line, lineJoin: .round)).cgPath.normalized()
    }

    // MARK: Tasks: two tasks in a box

    private static func list(_ full: Bool) -> Path {
        func box(_ by: CGFloat) -> Path { Path(roundedRect: CGRect(x: 3, y: 3, width: 18, height: 18).insetBy(dx: by, dy: by), cornerRadius: 5.4 - by, style: .continuous) }
        var sign = full ? box(0) : Path(drawn(box(line / 2)))
        // (Cut out of the ink, a line looks thinner than one of the same width.)
        let more: CGFloat = full ? 0.1 : 0
        for y in [9.25, 14.75] as [CGFloat] {
            let dot = 1.08 + more / 2, high = line + more
            sign.addEllipse(in: CGRect(x: 7.9 - dot, y: y - dot, width: 2 * dot, height: 2 * dot))
            sign.addPath(Path(roundedRect: CGRect(x: 11.2 - high / 2, y: y - high / 2, width: 5 + high, height: high), cornerRadius: high / 2))
        }
        return sign
    }

    // MARK: Goals: a card, and the next one behind it

    private static func cards(_ full: Bool) -> Path {
        func card(_ x: CGFloat, _ y: CGFloat, _ degrees: CGFloat, _ grown: CGFloat) -> Path {
            Path(roundedRect: CGRect(x: -5.45 - grown, y: -7.2 - grown, width: 10.9 + 2 * grown, height: 14.4 + 2 * grown), cornerRadius: 3.1 + grown, style: .continuous)
                .applying(CGAffineTransform(translationX: x, y: y).rotated(by: degrees * .pi / 180))
        }
        func front(_ grown: CGFloat) -> Path { card(8.35, 13.15, -7, grown) }
        func back(_ grown: CGFloat) -> Path { card(15.6, 10.8, 7, grown) }
        if full {
            var sign = Path(back(0).cgPath.subtracting(front(line * 0.95).cgPath))
            sign.addPath(front(0))
            return sign
        }
        // The line of the one behind runs into the line of the one in front.
        return Path(drawn(back(-line / 2)).subtracting(front(-line / 2).cgPath).union(drawn(front(-line / 2))))
    }

    // MARK: Roadmap: a navigator's arrow

    private static func arrow(_ full: Bool) -> Path {
        // (The corners are where its sides would meet: round, it is as large as the others.)
        let tip = CGPoint(x: 12, y: 0.5), right = CGPoint(x: 23.4, y: 23.4), notch = CGPoint(x: 12, y: 16.7), left = CGPoint(x: 0.6, y: 23.4)
        var path = Path()
        path.move(to: CGPoint(x: 6.3, y: 11.95))
        path.addArc(tangent1End: tip, tangent2End: right, radius: 2)
        path.addArc(tangent1End: right, tangent2End: notch, radius: 2)
        path.addArc(tangent1End: notch, tangent2End: left, radius: 2.4)
        path.addArc(tangent1End: left, tangent2End: tip, radius: 2)
        path.closeSubpath()
        return full ? path : Path(drawn(path))
    }

    // MARK: Analytics: its bars

    private static func bars(_ full: Bool) -> Path {
        var sign = Path()
        for (x, high) in [(4.75, 8), (12, 18), (19.25, 13)] as [(CGFloat, CGFloat)] {
            let wide = full ? 4.5 : line
            sign.addPath(Path(roundedRect: CGRect(x: x - wide / 2, y: 21 - high, width: wide, height: high), cornerRadius: full ? 1.5 : line / 2))
        }
        return sign
    }

    // MARK: Profile: a head and shoulders

    private static func person(_ full: Bool) -> Path {
        func head(_ by: CGFloat) -> Path { Path(ellipseIn: CGRect(x: 7.4, y: 2.9, width: 9.2, height: 9.2).insetBy(dx: by, dy: by)) }
        func body(_ g: CGFloat) -> Path {
            var s = Path()
            s.move(to: CGPoint(x: 3.8 - g, y: 18.6))
            s.addCurve(to: CGPoint(x: 12, y: 13.6 - g), control1: CGPoint(x: 3.8 - g, y: 15.6 - g / 2), control2: CGPoint(x: 7.5, y: 13.6 - g))
            s.addCurve(to: CGPoint(x: 20.2 + g, y: 18.6), control1: CGPoint(x: 16.5, y: 13.6 - g), control2: CGPoint(x: 20.2 + g, y: 15.6 - g / 2))
            s.addCurve(to: CGPoint(x: 17.8, y: 21 + g), control1: CGPoint(x: 20.2 + g, y: 20.1 + g * 0.6), control2: CGPoint(x: 19.3 + g / 2, y: 21 + g))
            s.addLine(to: CGPoint(x: 6.2, y: 21 + g))
            s.addCurve(to: CGPoint(x: 3.8 - g, y: 18.6), control1: CGPoint(x: 4.7 - g / 2, y: 21 + g), control2: CGPoint(x: 3.8 - g, y: 20.1 + g * 0.6))
            s.closeSubpath()
            return s
        }
        var sign = full ? head(0) : Path(drawn(head(line / 2)))
        sign.addPath(full ? body(0) : Path(drawn(body(-line / 2))))
        return sign
    }
}
