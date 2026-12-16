import SwiftUI

/// A pinch of the sky's dots, the sign of Speak (SkyMark.tsx): 21 dots on the sky's grid in a 16-point square, larger
/// and stronger in the middle, fading out toward the corners, in the color of the text around it. When its button is
/// pointed at (`wake` changes), the dots wake from the middle out, as a voice wakes the sky; with Reduce Motion they stay
/// still.
struct SkyMark: View {
    var size: CGFloat = 16
    /// Changes when its button is pointed at.
    var wake = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Dot: Identifiable, Sendable {
        let id: Int
        let x: CGFloat
        let y: CGFloat
        let r: CGFloat
        let opacity: Double
        /// When it wakes (s).
        let at: Double
    }

    /// Ring by ring from the middle: the dots' radius and opacity, when they wake, and where they are.
    private static let dots: [Dot] = {
        let rings: [(r: CGFloat, o: Double, at: Double, xy: [(CGFloat, CGFloat)])] = [
            (1.12, 1, 0, [(8, 8)]),
            (0.92, 1, 0.05, [(4.8, 8), (11.2, 8), (8, 4.8), (8, 11.2)]),
            (0.7, 1, 0.1, [(4.8, 4.8), (11.2, 4.8), (4.8, 11.2), (11.2, 11.2)]),
            (0.52, 0.72, 0.16, [(1.6, 8), (14.4, 8), (8, 1.6), (8, 14.4)]),
            (0.38, 0.5, 0.22, [(1.6, 4.8), (1.6, 11.2), (14.4, 4.8), (14.4, 11.2), (4.8, 1.6), (11.2, 1.6), (4.8, 14.4), (11.2, 14.4)]),
        ]
        var out: [Dot] = []
        for ring in rings {
            for (x, y) in ring.xy {
                out.append(Dot(id: out.count, x: x, y: y, r: ring.r, opacity: ring.o, at: ring.at))
            }
        }
        return out
    }()

    var body: some View {
        let k = size / 16
        let c = Tokens.Motion.outCurve
        let ease = UnitCurve.bezier(startControlPoint: UnitPoint(x: c.x1, y: c.y1), endControlPoint: UnitPoint(x: c.x2, y: c.y2))
        ZStack(alignment: .topLeading) {
            ForEach(Self.dots) { dot in
                let delay = max(dot.at, 0.001)
                Circle()
                    .opacity(dot.opacity)
                    .frame(width: 2 * dot.r * k, height: 2 * dot.r * k)
                    // (a keyframe at 38% of 620 ms: 1.5 times its size, eased out on the way there and back)
                    .keyframeAnimator(initialValue: 1.0, trigger: reduceMotion ? 0 : wake) { content, scale in
                        content.scaleEffect(scale)
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(1.0, duration: delay)
                            LinearKeyframe(1.5, duration: 0.2356, timingCurve: ease)
                            LinearKeyframe(1.0, duration: 0.3844, timingCurve: ease)
                        }
                    }
                    .position(x: dot.x * k, y: dot.y * k)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A button's words with the sky's sign before them (no sign for typing): the sign wakes as the pointer comes over.
struct SkyLabel: View {
    let title: String
    var mark = true
    @State private var wake = 0

    init(_ title: String, mark: Bool = true) {
        self.title = title
        self.mark = mark
    }

    var body: some View {
        HStack(spacing: 8) {
            if mark { SkyMark(wake: wake) }
            Text(title)
        }
        .onHover { if $0 { wake += 1 } }
    }
}
