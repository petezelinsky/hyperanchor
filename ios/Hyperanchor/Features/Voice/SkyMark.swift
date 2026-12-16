import SwiftUI

/// A pinch of the sky's dots, as the sign of Speak (src/components/sky/SkyMark.tsx): 21 dots on the sky's grid in a
/// 16-point square, larger and stronger in the middle, fading out toward the corners. When its button is pointed at (an
/// iPad's pointer) the dots wake from the middle out, as a voice wakes the sky; with Reduce Motion they stay still. It
/// takes the color of the text around it. Decorative: the button says what it is.
struct SkyMark: View {
    var size: CGFloat = 16

    @Environment(\.skyMarkWake) private var wake
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Ring by ring from the middle: the dots' radius and opacity, when they wake (seconds), and where they are.
    private struct Ring {
        let r: CGFloat
        let o: Double
        let at: Double
        let xy: [CGPoint]
    }

    private static let rings: [Ring] = [
        Ring(r: 1.12, o: 1, at: 0, xy: [CGPoint(x: 8, y: 8)]),
        Ring(r: 0.92, o: 1, at: 0.05, xy: [CGPoint(x: 4.8, y: 8), CGPoint(x: 11.2, y: 8), CGPoint(x: 8, y: 4.8), CGPoint(x: 8, y: 11.2)]),
        Ring(r: 0.7, o: 1, at: 0.1, xy: [CGPoint(x: 4.8, y: 4.8), CGPoint(x: 11.2, y: 4.8), CGPoint(x: 4.8, y: 11.2), CGPoint(x: 11.2, y: 11.2)]),
        Ring(r: 0.52, o: 0.72, at: 0.16, xy: [CGPoint(x: 1.6, y: 8), CGPoint(x: 14.4, y: 8), CGPoint(x: 8, y: 1.6), CGPoint(x: 8, y: 14.4)]),
        Ring(r: 0.38, o: 0.5, at: 0.22, xy: [
            CGPoint(x: 1.6, y: 4.8), CGPoint(x: 1.6, y: 11.2), CGPoint(x: 14.4, y: 4.8), CGPoint(x: 14.4, y: 11.2),
            CGPoint(x: 4.8, y: 1.6), CGPoint(x: 11.2, y: 1.6), CGPoint(x: 4.8, y: 14.4), CGPoint(x: 11.2, y: 14.4),
        ]),
    ]

    /// How long a dot's wake takes (the web's 620 ms `sky-wake`, at its largest at 38 %).
    private static let wakeTime = 0.62

    var body: some View {
        let k = size / 16
        ZStack(alignment: .topLeading) {
            ForEach(Self.rings.indices, id: \.self) { ring in
                let r = Self.rings[ring]
                ForEach(r.xy.indices, id: \.self) { i in
                    Circle()
                        .frame(width: 2 * r.r * k, height: 2 * r.r * k)
                        .keyframeAnimator(initialValue: CGFloat(1), trigger: reduceMotion ? 0 : wake) { dot, scale in
                            dot.scaleEffect(scale)
                        } keyframes: { _ in
                            KeyframeTrack {
                                LinearKeyframe(CGFloat(1), duration: max(0.001, r.at))
                                LinearKeyframe(CGFloat(1.5), duration: Self.wakeTime * 0.38, timingCurve: .easeOut)
                                LinearKeyframe(CGFloat(1), duration: Self.wakeTime * 0.62, timingCurve: .easeOut)
                            }
                        }
                        .opacity(r.o)
                        .position(x: r.xy[i].x * k, y: r.xy[i].y * k)
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

extension EnvironmentValues {
    /// Changes each time a Speak sign should wake (its button was pointed at).
    @Entry var skyMarkWake = 0
}

extension View {
    /// The Speak signs inside wake when this is pointed at (an iPad's pointer or trackpad).
    func wakesSkyMark() -> some View {
        modifier(SkyMarkWaker())
    }
}

private struct SkyMarkWaker: ViewModifier {
    @State private var wakes = 0

    func body(content: Content) -> some View {
        content
            .environment(\.skyMarkWake, wakes)
            .onHover { inside in
                if inside { wakes += 1 }
            }
    }
}

/// The Speak sign and a button's words ("Speak more"); the words alone where both don't fit on one line — two buttons
/// side by side on a narrow phone — so a button never grows a second line beside a button of one.
struct SkyLabel: View {
    let text: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                SkyMark()
                Text(text).lineLimit(1)
            }
            Text(text)
        }
    }
}
