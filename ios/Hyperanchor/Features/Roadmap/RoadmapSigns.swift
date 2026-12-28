import SwiftUI

/// A navigator's arrow, as in the disc that is you: 22 units to its disc's edge.
struct RoadmapArrow: Shape {
    static func path(_ s: Double) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [CGPoint(x: 0, y: -12.4 * s), CGPoint(x: 9.8 * s, y: 9.8 * s), CGPoint(x: 0, y: 5.6 * s), CGPoint(x: -9.8 * s, y: 9.8 * s)])
        path.closeSubpath()
        return path
    }

    func path(in rect: CGRect) -> Path {
        Path(Self.path(min(rect.width, rect.height) / 24)).offsetBy(dx: rect.midX, dy: rect.midY)
    }
}

/// The tick in a ring (a box of 16): M3.4 8.4 6.6 11.5 12.6 5.
struct RoadmapTick: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 16
        var p = Path()
        p.move(to: CGPoint(x: 3.4 * s, y: 8.4 * s))
        p.addLine(to: CGPoint(x: 6.6 * s, y: 11.5 * s))
        p.addLine(to: CGPoint(x: 12.6 * s, y: 5 * s))
        return p
    }
}

/// The ring of a step on the road: empty, done, left behind, or a plus where there is no step yet. Ticked, it fills, its tick
/// draws itself and a ripple goes out, as every box in the app does.
struct RoadmapRing: View {
    enum Kind: Hashable { case tick, late, plus, done }

    let kind: Kind
    /// Ticked a moment ago.
    var ticked = false
    /// Under the finger.
    var pressed = false
    let r: CGFloat
    let edge: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.panelSurface) private var surface
    @State private var pops = 0
    @State private var drawn: CGFloat = 1

    private var full: Bool { (ticked && kind != .done) || kind == .done && !ticked }

    var body: some View {
        // (The tick of something done is a little larger in its disc: there is no ring round it.)
        let mark = r * (kind == .done ? 1.5 : 1.12), line = mark / 16 * (r > 15 || kind == .done ? 2 : 2.4)
        ZStack {
            // (What it stands on ends under the ring's own edge: nothing of it shows round it, on a road in ink.)
            Circle()
                .inset(by: edge / 2)
                .fill(surface)
            Circle()
                .strokeBorder(kind == .late || kind == .done ? .checkRing : .ink, lineWidth: edge)
                .opacity(kind == .done && full ? 0 : 1)
            Circle()
                .fill(kind == .done ? .roadDone : .ink)
                .scaleEffect(full ? 1 : 0.7)
                .opacity(full ? 1 : 0)
            if kind == .plus {
                Path { p in
                    p.move(to: CGPoint(x: mark / 2, y: mark * 3 / 16))
                    p.addLine(to: CGPoint(x: mark / 2, y: mark * 13 / 16))
                    p.move(to: CGPoint(x: mark * 3 / 16, y: mark / 2))
                    p.addLine(to: CGPoint(x: mark * 13 / 16, y: mark / 2))
                }
                .stroke(.ink, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .frame(width: mark, height: mark)
            } else {
                RoadmapTick()
                    .trim(from: 0, to: full ? drawn : 0)
                    .stroke(.surface, style: StrokeStyle(lineWidth: line, lineCap: .round, lineJoin: .round))
                    .frame(width: mark, height: mark)
            }
        }
        .frame(width: r * 2, height: r * 2)
        .background {
            // The ripple.
            Circle()
                .fill(.ink)
                .keyframeAnimator(initialValue: Ripple(), trigger: pops) { view, now in
                    view.scaleEffect(now.scale).opacity(now.opacity)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        LinearKeyframe(1, duration: 0)
                        CubicKeyframe(r > 15 ? 1.8 : 2.1, duration: Tokens.Motion.data)
                    }
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(0.32, duration: 0)
                        CubicKeyframe(0, duration: Tokens.Motion.data)
                    }
                }
        }
        .keyframeAnimator(initialValue: 1.0, trigger: pops) { view, scale in
            view.scaleEffect(scale)
        } keyframes: { _ in
            CubicKeyframe(0.8, duration: 0.01)
            CubicKeyframe(1.1, duration: Tokens.Motion.move * 0.55)
            CubicKeyframe(1, duration: Tokens.Motion.move * 0.45)
        }
        .scaleEffect(pressed ? 0.92 : 1)
        .animation(.easeOut(duration: Tokens.Motion.press), value: pressed)
        .animation(.easeOut(duration: 0.18), value: full)
        .onChange(of: ticked) { _, now in
            guard now, kind != .done, !reduceMotion else { return }
            pops += 1
            drawn = 0
            withAnimation(Motion.out(Tokens.Motion.base).delay(0.05)) { drawn = 1 }
        }
        .accessibilityHidden(true)
    }

    private struct Ripple {
        var scale: CGFloat = 1
        var opacity: Double = 0
    }
}

/// Something in the way: a stone on the road, small and solid. A route steps aside for it (`RoadmapLayout.Bend`); a road
/// that goes straight on never touches it: what it stands on ends a little way off. `met`: a step is planned for it, and
/// only its outline is left.
struct RoadmapStone: View {
    let r: CGFloat
    var met = false
    @Environment(\.panelSurface) private var surface

    var body: some View {
        // (Its corners a little round, as the arrow's are.)
        let edge = max(1.4, r * 0.34)
        let stone = Lozenge().inset(by: edge / 2)
        ZStack {
            stone.stroke(surface, style: StrokeStyle(lineWidth: edge + r * 0.68, lineJoin: .round))
            stone.fill(met ? surface : .ink)
            stone.stroke(met ? .checkRing : .ink, style: StrokeStyle(lineWidth: edge, lineJoin: .round))
        }
        .frame(width: r * 2, height: r * 2)
        .accessibilityHidden(true)
    }

    /// A square on its corner.
    private struct Lozenge: InsettableShape {
        var inset: CGFloat = 0

        func path(in rect: CGRect) -> Path {
            let r = min(rect.width, rect.height) / 2 - inset * 2.squareRoot()
            var p = Path()
            p.move(to: CGPoint(x: rect.midX, y: rect.midY - r))
            p.addLine(to: CGPoint(x: rect.midX + r, y: rect.midY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.midY + r))
            p.addLine(to: CGPoint(x: rect.midX - r, y: rect.midY))
            p.closeSubpath()
            return p
        }

        func inset(by amount: CGFloat) -> Lozenge { Lozenge(inset: inset + amount) }
    }
}

/// Where a route arrives: the goal's own sign, a ring round its centre, at the road's end.
struct RoadmapEnd: View {
    let r: CGFloat
    let edge: CGFloat
    @Environment(\.panelSurface) private var surface

    var body: some View {
        ZStack {
            Circle().inset(by: edge / 2).fill(surface)
            Circle().strokeBorder(.ink, lineWidth: edge)
            Circle().fill(.ink).frame(width: r * 0.66, height: r * 0.66)
        }
        .frame(width: r * 2, height: r * 2)
        .accessibilityHidden(true)
    }
}

/// "Then": a way that goes on round a corner, as a navigator says what comes after the next turn (a box of 14).
struct RoadmapThen: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 14
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(3.2, 2.4))
        path.addArc(tangent1End: p(3.2, 9), tangent2End: p(5.5, 9), radius: 2.3 * s)
        path.addLine(to: p(11.4, 9))
        path.move(to: p(8.9, 6.4))
        path.addLine(to: p(11.5, 9))
        path.addLine(to: p(8.9, 11.6))
        return path
    }
}

/// A step Claude suggests: a ring of dashes.
struct RoadmapDashes: View {
    let r: CGFloat
    var edge: CGFloat = 2
    @Environment(\.panelSurface) private var surface

    var body: some View {
        let dash = 2 * .pi * r / 9
        Circle()
            .fill(surface)
            .frame(width: r * 2 + 2, height: r * 2 + 2)
            .overlay {
                Circle()
                    .stroke(.checkRing, style: StrokeStyle(lineWidth: edge, dash: [dash * 0.6, dash * 0.4], dashPhase: dash * 0.3))
                    .frame(width: r * 2, height: r * 2)
            }
            .accessibilityHidden(true)
    }
}
