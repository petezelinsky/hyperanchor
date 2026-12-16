import SwiftUI

/// The map, painted: the scene's canvas calls (`RoadmapScene.ops`, draw.ts) in their order. Nothing is measured or
/// decided here, so a frame costs only its paint.
struct RoadmapCanvas: View {
    let scene: RoadmapScene
    let inks: RoadmapInks

    var body: some View {
        Canvas(opaque: true, rendersAsynchronously: false) { ctx, size in
            RoadmapPainter.paint(scene, inks: inks, size: size, in: &ctx)
        }
        .accessibilityHidden(true)
    }
}

@MainActor
enum RoadmapPainter {
    static func paint(_ scene: RoadmapScene, inks: RoadmapInks, size: CGSize, in ctx: inout GraphicsContext) {
        let bg = inks(.bg)
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(bg))
        func circle(_ c: CGPoint, _ r: Double) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        func through(_ points: [CGPoint]) -> Path {
            var p = Path()
            p.addLines(points)
            return p
        }
        for op in scene.ops {
            switch op {
            case .rect(let r, let ink):
                ctx.fill(Path(r), with: .color(inks(ink)))
            case .roundRect(let r, let radius, let ink):
                ctx.fill(Path(roundedRect: r, cornerRadius: max(0, min(radius, r.width / 2, r.height / 2)), style: .circular),
                         with: .color(inks(ink)))
            case .line(let points, let ink, let width, let dots):
                let style = if let dots {
                    StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: [0.01, dots.gap], dashPhase: dots.phase)
                } else {
                    StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round)
                }
                ctx.stroke(through(points), with: .color(inks(ink)), style: style)
            case .mark(let points, let ink, let width):
                ctx.stroke(through(points), with: .color(inks(ink)), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            case .disc(let c, let r, let ink):
                ctx.fill(circle(c, r), with: .color(inks(ink)))
            case .ring(let c, let r, let ink, let width, let dash):
                let p = circle(c, r)
                ctx.fill(p, with: .color(bg))
                ctx.stroke(p, with: .color(inks(ink)), style: StrokeStyle(lineWidth: width, dash: dash.map { CGFloat($0) }))
            case .diamond(let c, let r, let stroke, let width, let fill):
                var p = Path()
                p.addLines([CGPoint(x: c.x, y: c.y - r), CGPoint(x: c.x + r, y: c.y), CGPoint(x: c.x, y: c.y + r), CGPoint(x: c.x - r, y: c.y)])
                p.closeSubpath()
                ctx.fill(p, with: .color(inks(fill)))
                ctx.stroke(p, with: .color(inks(stroke)), style: StrokeStyle(lineWidth: width, lineJoin: .miter))
            case .text(let t, let x, let y, let font, let ink, let halo):
                word(t, x: x, y: y, font: font, color: inks(ink), halo: halo ? bg : nil, in: &ctx)
            }
        }
    }

    /// Words on a baseline: their letters' outlines, with a rim of the page round them when asked (`strokeText` with a
    /// 4 px line under `fillText`).
    private static func word(_ t: String, x: Double, y: Double, font: RoadmapScene.Font, color: Color, halo: Color?,
                             in ctx: inout GraphicsContext) {
        let line = RoadmapText.shared.line(t, font)
        guard let path = line.path else {
            // a letter without an outline (an emoji): the words as text
            let text = Text(t).font(Font(RoadmapText.uiFont(font) as CTFont)).foregroundStyle(color)
            ctx.draw(text, at: CGPoint(x: x, y: y), anchor: .bottomLeading)
            return
        }
        let placed = path.applying(CGAffineTransform(translationX: x, y: y))
        if let halo {
            ctx.stroke(placed, with: .color(halo), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        ctx.fill(placed, with: .color(color))
    }
}

/// You: an arrow on today's line, on the way you are on, pointing up the map (roadmap.css `.rm-you`): the page's ink
/// with a rim of the page round it. It stands still.
struct RoadmapYou: View {
    var body: some View {
        ZStack {
            Arrow().stroke(.surface, style: StrokeStyle(lineWidth: 4, lineJoin: .round))
            Arrow().fill(.ink)
        }
        .frame(width: 30, height: 30)
        .rotationEffect(.degrees(-90))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// "M20.4 12 4.8 4.6 8.7 12 4.8 19.4Z" in a 24 box, pointing right.
    private struct Arrow: Shape {
        func path(in rect: CGRect) -> Path {
            let k = rect.width / 24
            var p = Path()
            p.addLines([CGPoint(x: 20.4 * k, y: 12 * k), CGPoint(x: 4.8 * k, y: 4.6 * k), CGPoint(x: 8.7 * k, y: 12 * k),
                        CGPoint(x: 4.8 * k, y: 19.4 * k)])
            p.closeSubpath()
            return p
        }
    }
}
