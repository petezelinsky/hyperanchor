import SwiftUI

/// The timer's sign in the bar: a clock's face while nothing runs. Started, its hands are gone and it is wound up: a full disc, which goes
/// clockwise until nothing of it is left. That is all there is of the timer while one works. The time up, the hands are back.
struct FocusSign: View {
    let clock: FocusClock
    var size: CGFloat = 20
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let running = clock.running
        TimelineView(FocusSeconds(start: clock.beat)) { context in
            ZStack {
                Slice(left: running ? clock.left(at: context.date) / max(1, clock.total) : 0)
                    .fill(.ink)
                    .padding(Icon.stroke + 1.75)
                Circle()
                    .strokeBorder(.ink, lineWidth: Icon.stroke)
                Hands()
                    .trim(from: 0, to: running ? 0 : 1)
                    .stroke(.ink, style: StrokeStyle(lineWidth: Icon.stroke, lineCap: .round, lineJoin: .round))
                    .opacity(running ? 0 : 1)
            }
            .animation(reduceMotion ? Motion.reduced : .smooth(duration: 0.55), value: running)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// What is left of a disc from which the time gone by is cut, from twelve o'clock on.
    struct Slice: Shape {
        var left: Double
        var animatableData: Double { get { left } set { left = newValue } }

        func path(in rect: CGRect) -> Path {
            guard left > 0.001 else { return Path() }
            guard left < 0.999 else { return Path(ellipseIn: rect) }
            let middle = CGPoint(x: rect.midX, y: rect.midY)
            var path = Path()
            path.move(to: middle)
            path.addArc(center: middle, radius: rect.width / 2, startAngle: .degrees(270 - 360 * left), endAngle: .degrees(270), clockwise: false)
            path.closeSubpath()
            return path
        }
    }

    /// Four o'clock: the long one up, the short one down to the right.
    private struct Hands: Shape {
        func path(in rect: CGRect) -> Path {
            let k = rect.width / 20
            var path = Path()
            path.move(to: CGPoint(x: rect.midX, y: rect.midY - 4.9 * k))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.midY + 0.3 * k))
            path.addLine(to: CGPoint(x: rect.midX + 3.5 * k, y: rect.midY + 2.3 * k))
            return path
        }
    }
}
