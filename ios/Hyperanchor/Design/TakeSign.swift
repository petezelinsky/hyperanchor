import SwiftUI

/// "Take it", at the end of a line that is only offered (a task for the day, a goal's step): a bare plus, in
/// the one line every sign is drawn with. Taken, it turns into the tick.
struct TakeSign: View {
    var taken = false
    var size: CGFloat = 13
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line = StrokeStyle(lineWidth: Icon.stroke, lineCap: .round, lineJoin: .round)
        ZStack {
            PlusShape()
                .stroke(.ink, style: line)
                .frame(width: size, height: size)
                .rotationEffect(.degrees(taken ? 90 : 0))
                .scaleEffect(taken ? 0.5 : 1)
                .opacity(taken ? 0 : 1)
            Checkmark()
                .trim(from: 0, to: taken ? 1 : 0)
                .stroke(.ink3, style: line)
                .frame(width: size + 4, height: size + 4)
                .opacity(taken ? 1 : 0)
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion), value: taken)
        .accessibilityHidden(true)
    }
}

/// A plus as thin as the other signs, its round ends within its frame.
struct PlusShape: Shape {
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: Icon.stroke / 2, dy: Icon.stroke / 2)
        return Path { path in
            path.move(to: CGPoint(x: r.midX, y: r.minY))
            path.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            path.move(to: CGPoint(x: r.minX, y: r.midY))
            path.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        }
    }
}
