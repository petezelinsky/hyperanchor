import SwiftUI

/// A task on its way (Speak): its place in the list, kept by a line of the sky's stars until its words are known.
struct ComingRow: View {
    @Environment(\.narrowWindow) private var narrow
    @TextScale(relativeTo: .callout) private var scale: CGFloat

    var body: some View {
        let firstLine = (narrow ? 50 : 48) * scale
        HStack(alignment: .top, spacing: 0) {
            Circle()
                .strokeBorder(.checkRing, lineWidth: 1.5)
                .frame(width: 18, height: 18)
                .frame(width: 30, height: firstLine, alignment: .leading)
            // (the line of stars right where the title will stand)
            Text(verbatim: " ")
                .font(.token(Tokens.Typography.callout))
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .leading) { StarLine() }
                .padding(.vertical, (narrow ? 14 : 13) * scale)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: firstLine, alignment: .top)
        .background { TaskCardFace(done: false, picked: false) }
        .cardRow(wide: !narrow)
        .accessibilityHidden(true)
    }
}

/// A line of the sky's stars, a soft light going over them (the web's `.star-line`): three rows of dots on the sky's grid,
/// going out toward the right.
struct StarLine: View {
    nonisolated static let most: CGFloat = 232
    static let height: CGFloat = 24
    private static let pitch: CGFloat = 8
    /// How long the light takes from one end to the other.
    private static let sweep = 1.3

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let at = timeline.date.timeIntervalSinceReferenceDate / Self.sweep
                draw(&context, width: size.width, light: reduceMotion ? nil : at - at.rounded(.down))
            }
        }
        .frame(maxWidth: Self.most)
        .frame(height: Self.height)
    }

    /// `light`: how far along its way the light is, 0…1. (It starts and ends just outside the line.)
    private func draw(_ context: inout GraphicsContext, width: CGFloat, light: Double?) {
        let color = GraphicsContext.Shading.color(Tokens.skyStar.color)
        let middle: Double? = light.map { 1.8 * $0 - 0.4 }
        for column in 0..<Int(width / Self.pitch) {
            let x = (CGFloat(column) + 0.5) * Self.pitch
            let along = Double(x / width)
            let away = min(1, 2 - 2 * along)
            let lit = middle.map { max(0, 1 - abs(along - $0) / 0.44) } ?? 0
            for row in 0..<3 {
                let center = CGPoint(x: x, y: (CGFloat(row) + 0.5) * Self.pitch)
                dot(&context, color, center, radius: 1.1, strength: 0.24 * away)
                // Now and then a larger one.
                let large = (row == 0 && column % 5 == 1) || (row == 2 && column % 7 == 3)
                if lit > 0 { dot(&context, color, center, radius: large ? 1.7 : 1.3, strength: lit * away) }
            }
        }
    }

    private func dot(_ context: inout GraphicsContext, _ color: GraphicsContext.Shading, _ center: CGPoint, radius: CGFloat, strength: Double) {
        context.opacity = strength
        context.fill(Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)), with: color)
    }
}
