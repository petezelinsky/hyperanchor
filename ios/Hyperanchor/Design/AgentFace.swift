import SwiftUI

/// The agent, whoever it is one talks to: a round face in a bubble, with two round eyes (never upright pills: those are Grok's
/// bot). It is one of the signs of the row at iPhone's foot (`TabGlyph`), and on its own page it says what it says, looking where it works.
struct AgentFace: View {
    var full = true
    var size: CGFloat = TabGlyph.size
    /// The eyes shut for a moment each time this changes to true, and now and then after that (`alive`).
    var blinks = false
    var alive = false
    /// Where it looks: a part of the way to the sides and up and down, -1…1.
    var look: CGSize = .zero
    /// Glad of what it did: the eyes are two small arcs.
    var glad = false
    var asleep = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shut = false

    var body: some View {
        Drawn(full: full, open: shut || glad || asleep ? 0.12 : 1, glad: glad ? 1 : 0, x: look.width, y: look.height)
            .fill(style: FillStyle(eoFill: true))
            .frame(width: size, height: size)
            .animation(.easeInOut(duration: 0.09), value: shut)
            .animation(.easeOut(duration: 0.16), value: asleep)
            .animation(.easeOut(duration: 0.18), value: glad)
            .animation(reduceMotion ? nil : .smooth(duration: 0.34), value: look)
            .task(id: blinks) {
                guard blinks, !reduceMotion else { return }
                await blink(after: 0.24)
            }
            .task(id: alive) {
                guard alive, !reduceMotion else { return }
                while !Task.isCancelled { await blink(after: .random(in: 3.2...6)) }
            }
            .accessibilityHidden(true)
    }

    private func blink(after seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
        guard !Task.isCancelled else { return }
        shut = true
        try? await Task.sleep(for: .seconds(0.12))
        shut = false
    }

    private struct Drawn: Shape {
        let full: Bool
        /// The eyes: 1 open, 0 shut.
        var open: CGFloat
        var glad: CGFloat
        var x: CGFloat
        var y: CGFloat

        var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
            get { AnimatablePair(AnimatablePair(open, glad), AnimatablePair(x, y)) }
            set { (open, glad, x, y) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second) }
        }

        func path(in rect: CGRect) -> Path {
            let k = rect.width / 24
            var sign = full ? Self.bubble(0) : Self.outline
            for side in [-1, 1] as [CGFloat] {
                let wide: CGFloat = 3, high = max(1.1, wide * open)
                let at = CGPoint(x: 12 + side * 3.05 + x * 2.1, y: 11.7 + y * 1.9)
                if glad > 0.02 {
                    var arc = Path()
                    arc.move(to: CGPoint(x: at.x - 1.6 * glad, y: at.y + 0.9 * glad))
                    arc.addQuadCurve(to: CGPoint(x: at.x + 1.6 * glad, y: at.y + 0.9 * glad), control: CGPoint(x: at.x, y: at.y - 2.5 * glad))
                    sign.addPath(Path(arc.strokedPath(StrokeStyle(lineWidth: 1.7, lineCap: .round)).cgPath.normalized()))
                } else {
                    // (Shutting, a round one gets flat.)
                    sign.addPath(Path(ellipseIn: CGRect(x: at.x - wide / 2, y: at.y - high / 2, width: wide, height: high)))
                }
            }
            return sign.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: k, y: k))
        }

        private static func bubble(_ by: CGFloat) -> Path {
            let r = 9 - by, small = 3 - by
            return UnevenRoundedRectangle(topLeadingRadius: r, bottomLeadingRadius: small, bottomTrailingRadius: r, topTrailingRadius: r, style: .continuous)
                .path(in: CGRect(x: 3, y: 3, width: 18, height: 18).insetBy(dx: by, dy: by))
        }

        private static let outline = Path(bubble(Icon.stroke / 2).strokedPath(StrokeStyle(lineWidth: Icon.stroke, lineJoin: .round)).cgPath.normalized())
    }
}

/// The face at work: it looks at the day it is about, at the line while they write, and now and then around. Still with
/// Reduce Motion.
struct AgentLooks: View {
    enum Look: Equatable {
        case around, field, asks, glad
        /// What it offers, under it.
        case down
        /// Along the lines of what it reads.
        case reads
        /// Up, as one who thinks.
        case thinks
    }

    let look: Look
    var size: CGFloat = TabGlyph.size
    var asleep = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glance: CGSize = .zero
    @State private var glad = false

    var body: some View {
        AgentFace(size: size, blinks: look != .around && look != .down, alive: !asleep, look: reduceMotion || asleep ? .zero : eyes, glad: glad, asleep: asleep)
            .rotationEffect(.degrees(look == .asks && !reduceMotion ? 8 : 0), anchor: .bottomLeading)
            .animation(.spring(duration: 0.5, bounce: 0.35), value: look == .asks)
            .task(id: look) {
                glance = .zero
                glad = look == .glad
                if glad {
                    try? await Task.sleep(for: .seconds(1.5))
                    glad = false
                }
                if look == .reads, !reduceMotion {
                    var i = 0
                    while !Task.isCancelled {
                        glance = CGSize(width: -1 + CGFloat(i) / 3, height: 0.5)
                        i = (i + 1) % 7
                        try? await Task.sleep(for: .seconds(0.2))
                    }
                    return
                }
                guard look == .around || look == .glad || look == .down, !reduceMotion else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(.random(in: 2.6...5)))
                    guard !Task.isCancelled else { return }
                    glance = [CGSize(width: 0.8, height: 0), CGSize(width: -0.5, height: 0.2), CGSize(width: 0.6, height: -0.8)].randomElement()!
                    try? await Task.sleep(for: .seconds(.random(in: 0.7...1.3)))
                    glance = .zero
                }
            }
    }

    private var eyes: CGSize {
        switch look {
        case .around, .glad, .reads: glance
        case .field: CGSize(width: 0.5, height: 1)
        case .asks: .zero
        case .down: glance == .zero ? CGSize(width: 0, height: 1) : glance
        case .thinks: CGSize(width: 0.7, height: -0.9)
        }
    }
}
