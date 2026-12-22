import SwiftUI

/// The four-pointed spark (the web's `SparkIcon`, on its 16-unit grid).
struct SparkGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 16
        let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(8, 2.25))
        path.addCurve(to: p(13.75, 8), control1: p(8.3, 6.3), control2: p(9.7, 7.7))
        path.addCurve(to: p(8, 13.75), control1: p(9.7, 8.3), control2: p(8.3, 9.7))
        path.addCurve(to: p(2.25, 8), control1: p(7.7, 9.7), control2: p(6.3, 8.3))
        path.addCurve(to: p(8, 2.25), control1: p(6.3, 7.7), control2: p(7.7, 6.3))
        path.closeSubpath()
        return path
    }
}

/// The AI's sign, one everywhere: a slender four-pointed spark drawn as a line, and filled only where what it writes is
/// there already (Analytics' summary of the period, as on the web). It takes the size it is given. Breathing while Claude
/// works (a quarter turn in and smaller, and back, every 1.6 seconds); a quarter turn, a little larger, under the pointer.
/// Still with Reduce Motion.
struct SparkMark: View {
    var filled = false
    var breathing = false
    var turned = false
    /// Its line; the family's at its size, unless the signs beside it are drawn with another.
    var line: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !breathing || reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            let breath = breathing && !reduceMotion ? (1 - cos(2 * .pi * t)) / 2 : 0
            glyph
                .rotationEffect(.degrees(90 * breath))
                .scaleEffect(1 - 0.22 * breath)
        }
        .rotationEffect(.degrees(turned && !reduceMotion ? 90 : 0))
        .scaleEffect(turned && !reduceMotion ? 1.12 : 1)
        .animation(Motion.out(Tokens.Motion.data), value: turned)
        .accessibilityHidden(true)
    }

    private var glyph: some View {
        GeometryReader { g in
            ZStack {
                if filled { SparkGlyph().fill(.foreground) }
                SparkGlyph().stroke(.foreground, style: StrokeStyle(lineWidth: line ?? Icon.line(g.size.width), lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// The AI's sign beside words: `size` points, sitting on their line as a symbol would.
struct Spark: View {
    var size: CGFloat = 12
    var breathing = false

    var body: some View {
        SparkMark(breathing: breathing)
            .frame(width: size, height: size)
            .alignmentGuide(.firstTextBaseline) { $0[.bottom] - size * 0.14 }
            .alignmentGuide(.lastTextBaseline) { $0[.bottom] - size * 0.14 }
    }
}
