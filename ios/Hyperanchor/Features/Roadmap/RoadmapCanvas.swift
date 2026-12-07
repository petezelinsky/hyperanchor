import SwiftUI

/// The road, painted: a frame the model has already worked out (`RoadmapScene`), in its order. Nothing is measured or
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

/// The web's canvas calls for each kind of item (draw.ts): lines with flat ends, rings of the ground with a line
/// around, words with a ring of the ground around their letters.
@MainActor
enum RoadmapPainter {
    static func paint(_ scene: RoadmapScene, inks: RoadmapInks, size: CGSize, in ctx: inout GraphicsContext) {
        let land = inks(.land)
        ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(land))
        func clipped(_ clip: Double?, _ draw: (inout GraphicsContext) -> Void) {
            guard let clip else { return draw(&ctx) }
            var c = ctx
            c.clip(to: Path(CGRect(x: 0, y: clip, width: size.width, height: max(0, size.height + 400 - clip))))
            draw(&c)
        }
        func circle(_ c: CGPoint, _ r: Double) -> Path {
            Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        for item in scene.items {
            switch item {
            case .band(let outline, let end, let r, let ink, let alpha):
                let color = inks(ink).opacity(alpha)
                var p = Path()
                p.addLines(outline)
                p.closeSubpath()
                ctx.fill(p, with: .color(color))
                if let end { ctx.fill(circle(end, r), with: .color(color)) }
            case .tick(let y, let alpha):
                var p = Path()
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: 10, y: y))
                ctx.stroke(p, with: .color(inks(.tick).opacity(alpha)), style: StrokeStyle(lineWidth: 1, lineCap: .butt))
            case .pill(let rect, let ink, let alpha):
                let r = max(0, min(9, rect.width / 2, rect.height / 2))
                ctx.fill(Path(roundedRect: rect, cornerRadius: r, style: .circular), with: .color(inks(ink).opacity(alpha)))
            case .line(let from, let to, let width, let ink, let clip):
                var p = Path()
                p.move(to: from)
                p.addLine(to: to)
                clipped(clip) { $0.stroke(p, with: .color(inks(ink)), style: StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round)) }
            case .branch(let from, let to, let c1, let c2, let end, let width, let ink, let clip):
                var p = Path()
                p.move(to: from)
                p.addLine(to: to)
                p.addCurve(to: end, control1: c1, control2: c2)
                clipped(clip) { $0.stroke(p, with: .color(inks(ink)), style: StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .round)) }
            case .fade(let rect, let clear, let solid, let clip):
                let shade = GraphicsContext.Shading.linearGradient(Gradient(colors: [land.opacity(0), land]),
                                                                   startPoint: CGPoint(x: 0, y: clear), endPoint: CGPoint(x: 0, y: solid))
                clipped(clip) { $0.fill(Path(rect), with: shade) }
            case .glint(let x, let from, let to, let width, let alpha, let clip):
                var p = Path()
                p.move(to: CGPoint(x: x, y: from))
                p.addLine(to: CGPoint(x: x, y: to))
                let shade = GraphicsContext.Shading.linearGradient(
                    Gradient(stops: [.init(color: land.opacity(0), location: 0), .init(color: land.opacity(alpha), location: 0.5),
                                     .init(color: land.opacity(0), location: 1)]),
                    startPoint: CGPoint(x: 0, y: from), endPoint: CGPoint(x: 0, y: to))
                clipped(clip) { $0.stroke(p, with: shade, style: StrokeStyle(lineWidth: width, lineCap: .butt)) }
            case .disc(let center, let radius, let ink, let alpha):
                ctx.fill(circle(center, radius), with: .color(inks(ink).opacity(alpha)))
            case .ring(let center, let radius, let width, let ink, let alpha):
                let p = circle(center, radius)
                ctx.fill(p, with: .color(land.opacity(alpha)))
                ctx.stroke(p, with: .color(inks(ink).opacity(alpha)), lineWidth: width)
            case .circle(let center, let radius, let width, let ink, let alpha):
                ctx.stroke(circle(center, radius), with: .color(inks(ink).opacity(alpha)), lineWidth: width)
            case .label(let l):
                word(l, land: land, inks: inks, in: &ctx)
            }
        }
    }

    /// A word: its letters' outlines, with a ring of the ground around them when it asks for one (`strokeText` with a
    /// 4 px line under `fillText`). The line's middle is at `y`.
    private static func word(_ l: RoadmapScene.Label, land: Color, inks: RoadmapInks, in ctx: inout GraphicsContext) {
        let line = RoadmapText.shared.line(l.text, l.font)
        let x = l.right ? l.x - line.width : l.x
        let color = inks(l.ink).opacity(l.alpha)
        guard let path = line.path else {
            // a letter without an outline (an emoji): the words as text
            let text = Text(l.text).font(Font(RoadmapText.uiFont(l.font) as CTFont)).foregroundStyle(color)
            ctx.draw(text, at: CGPoint(x: x, y: l.y), anchor: .leading)
            return
        }
        let placed = path.applying(CGAffineTransform(translationX: x, y: l.y + line.drop))
        if l.halo {
            ctx.stroke(placed, with: .color(land.opacity(l.alpha)), style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
        }
        ctx.fill(placed, with: .color(color))
    }
}

/// Where you stand: a dot with a ring of the ground, and a halo that breathes (still, with Reduce Motion).
struct RoadmapMarker: View {
    let reduceMotion: Bool
    @State private var breathing = false

    var body: some View {
        ZStack {
            Circle()
                .fill(.ink)
                .frame(width: 64, height: 64)
                .scaleEffect(reduceMotion ? 1 : breathing ? 1 : 0.6)
                .opacity(reduceMotion ? 0.1 : breathing ? 0.07 : 0.15)
            Circle()
                .fill(.ink)
                .overlay { Circle().strokeBorder(.surface, lineWidth: 5) }
                .frame(width: 30, height: 30)
                .elevation(Tokens.Shadow.pin, in: Circle())
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { breathing = true }
        }
        .onChange(of: reduceMotion) { _, calm in
            if calm { breathing = false }
        }
    }
}
