import SwiftUI

/// The checkbox: a circle, as on the web (ui.tsx `Checkbox`): an outlined ring when open, filled with
/// the accent (black and white by default) with the tick when done. Completing a task: the box pops, the tick draws
/// itself and a ripple goes out — only for a change made just now, never for tasks that were already done.
/// Reduce Motion: a plain fade. A task in parts draws how far along it is round the open box, from the top.
struct CheckCircle: View {
    let checked: Bool
    var size: CGFloat = 20
    /// A task in parts: how far along it is (0 to 1), a line drawn round the box from the top centre.
    var progress: Double?
    /// What is done no longer stands out: once its tick has played, it is a gray tick on a pale disc.
    var quiet = false

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var celebrations = 0
    @State private var drawn: CGFloat
    /// Ticked a moment ago.
    @State private var fresh = false

    init(checked: Bool, size: CGFloat = 20, progress: Double? = nil, quiet: Bool = false) {
        self.checked = checked
        self.size = size
        self.progress = progress
        self.quiet = quiet
        _drawn = State(initialValue: checked ? 1 : 0)
    }

    /// Round at every size (the web's `Checkbox` too).
    private var radius: CGFloat { size / 2 }
    private var box: RoundedRectangle { RoundedRectangle(cornerRadius: radius, style: .continuous) }

    var body: some View {
        let quiet = quiet && !fresh
        ZStack {
            box
                .fill(.surface)
                .strokeBorder(.checkRing, lineWidth: 1.5)
                .opacity(checked ? 0 : 1)
            if let progress {
                BoxRing(radius: radius)
                    .trim(from: 0, to: max(0, min(1, progress)))
                    .stroke(palette.accent, lineWidth: 1.5)
                    .opacity(checked ? 0 : 1)
                    .animation(Motion.out(Tokens.Motion.data), value: progress)
            }
            box
                .fill(quiet ? AnyShapeStyle(.ink.opacity(0.07)) : AnyShapeStyle(palette.accent))
                .scaleEffect(checked ? 1 : 0.7)
                .opacity(checked ? 1 : 0)
            // The tick keeps about the same weight (1.6 pt) in a box of any size.
            Checkmark()
                .trim(from: 0, to: drawn)
                .stroke(quiet ? AnyShapeStyle(.ink3) : AnyShapeStyle(palette.onAccent), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.72, height: size * 0.72)
        }
        .frame(width: size, height: size)
        .background {
            // The ripple.
            box
                .fill(palette.accent)
                .keyframeAnimator(initialValue: Ripple(), trigger: celebrations) { view, r in
                    view.scaleEffect(r.scale).opacity(r.opacity)
                } keyframes: { _ in
                    KeyframeTrack(\.scale) {
                        LinearKeyframe(1, duration: 0)
                        CubicKeyframe(2.1, duration: Tokens.Motion.data)
                    }
                    KeyframeTrack(\.opacity) {
                        LinearKeyframe(0.4, duration: 0)
                        CubicKeyframe(0, duration: Tokens.Motion.data)
                    }
                }
        }
        .keyframeAnimator(initialValue: 1.0, trigger: celebrations) { view, scale in
            view.scaleEffect(scale)
        } keyframes: { _ in
            // The web's check-pop: 0.75 → 1.12 → 1 over 360 ms.
            CubicKeyframe(0.75, duration: 0.01)
            CubicKeyframe(1.12, duration: Tokens.Motion.move * 0.55)
            CubicKeyframe(1, duration: Tokens.Motion.move * 0.45)
        }
        .animation(.easeOut(duration: 0.2), value: checked)
        .task(id: fresh) {
            guard fresh else { return }
            try? await Task.sleep(for: .milliseconds(900))
            if !Task.isCancelled { withAnimation(.easeOut(duration: Tokens.Motion.move)) { fresh = false } }
        }
        .onChange(of: checked) { _, now in
            fresh = now && self.quiet
            if now, !reduceMotion {
                celebrations += 1
                drawn = 0
                withAnimation(Motion.out(Tokens.Motion.base).delay(0.06)) { drawn = 1 }
            } else {
                withAnimation(.easeOut(duration: Tokens.Motion.fast)) { drawn = now ? 1 : 0 }
            }
        }
    }

    private struct Ripple {
        var scale: CGFloat = 1
        var opacity: Double = 0
    }
}

/// The middle of a box's 1.5-point edge, from the top centre round to the right (`ringPath` on the web).
struct BoxRing: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let a = rect.minX + 0.75, b = rect.maxX - 0.75, top = rect.minY + 0.75, bottom = rect.maxY - 0.75
        let r = max(0, radius - 0.75)
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: top))
        p.addLine(to: CGPoint(x: b - r, y: top))
        p.addArc(center: CGPoint(x: b - r, y: top + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: b, y: bottom - r))
        p.addArc(center: CGPoint(x: b - r, y: bottom - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: a + r, y: bottom))
        p.addArc(center: CGPoint(x: a + r, y: bottom - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: a, y: top + r))
        p.addArc(center: CGPoint(x: a + r, y: top + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// The tick, in a 12×12 box: M2.6 6.3 5 8.6 9.4 3.7 (as on the web).
struct Checkmark: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 12
        var p = Path()
        p.move(to: CGPoint(x: 2.6 * s, y: 6.3 * s))
        p.addLine(to: CGPoint(x: 5 * s, y: 8.6 * s))
        p.addLine(to: CGPoint(x: 9.4 * s, y: 3.7 * s))
        return p
    }
}

/// A tappable checkbox with a 44-point target and a VoiceOver label. (What it does is felt where it is done: `toggle`.)
struct TaskCheckbox: View {
    let task: TaskItem
    var size: CGFloat = 20
    /// Done and put away.
    var quiet = false
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            CheckCircle(checked: task.done, size: size, progress: Parts.progress(task), quiet: quiet)
                .frame(width: max(44, size + 16), height: max(44, size + 16))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(task.done ? tr("Mark “{title}” as open", ["title": task.title]) : tr("Mark “{title}” as done", ["title": task.title]))
        .accessibilityValue(task.done ? tr("Done") : tr("Open"))
        .accessibilityIdentifier("checkbox")
    }
}

/// A small ring that fills with the accent (0…1).
struct ProgressRing: View {
    let value: Double
    var size: CGFloat = 16
    var lineWidth: CGFloat = 2.5
    @Environment(\.palette) private var palette

    var body: some View {
        ZStack {
            Circle().stroke(palette.accentTrack, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, value)))
                .stroke(palette.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .opacity(value > 0 ? 1 : 0)
        }
        .padding(lineWidth / 2)
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.7), value: value)
        .accessibilityHidden(true)
    }
}

/// Wraps a small mark; when `active` turns on (not at first appearance), a ring of confetti bursts from it.
struct Burst<Content: View>: View {
    let active: Bool
    var radius: CGFloat = 16
    @ViewBuilder let content: Content

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bursts = 0

    var body: some View {
        content
            .overlay {
                if bursts > 0 {
                    ZStack {
                        ForEach(0..<8, id: \.self) { i in
                            Particle(index: i, color: color(i), distance: radius + CGFloat(i % 3) * radius * 0.31)
                        }
                    }
                    .id(bursts)
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: active) { was, now in
                if now, !was, !reduceMotion { bursts += 1 }
            }
    }

    private func color(_ i: Int) -> Color {
        [palette.accent, .ink3, palette.accentTrack, palette.accent, .ink4, palette.accent, palette.accentTrack, .ink3][i]
    }

    private struct Particle: View {
        let index: Int
        let color: Color
        let distance: CGFloat
        @State private var out = false

        var body: some View {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
                .offset(y: out ? -distance : 0)
                .scaleEffect(out ? 0.4 : 1)
                .opacity(out ? 0 : 1)
                .rotationEffect(.degrees(Double(index) * 45 + 20))
                .onAppear {
                    withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.8).delay(Double(index) * 0.015)) { out = true }
                }
        }
    }
}

/// A shower of confetti for closing a whole day. Falls with gravity, then clears; nothing with Reduce Motion.
struct ConfettiView: View {
    /// Changes to fire again.
    let trigger: Int
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?

    private struct Piece {
        let angle: Double, speed: Double, spin: Double, size: CGSize, colorIndex: Int, delay: Double
    }

    private static let pieces: [Piece] = (0..<36).map { i in
        var g = SeededGenerator(seed: UInt64(i * 7919 + 13))
        return Piece(
            angle: Double.random(in: -150 ... -30, using: &g) * .pi / 180,
            speed: Double.random(in: 260...520, using: &g),
            spin: Double.random(in: -8...8, using: &g),
            size: CGSize(width: Double.random(in: 5...9, using: &g), height: Double.random(in: 3...5, using: &g)),
            colorIndex: i % 4,
            delay: Double.random(in: 0...0.12, using: &g)
        )
    }

    var body: some View {
        TimelineView(.animation(paused: start == nil)) { timeline in
            Canvas { context, size in
                guard let start else { return }
                let t = timeline.date.timeIntervalSince(start)
                let colors = [palette.accent, palette.accentTrack, Color.ink3, palette.accent]
                let origin = CGPoint(x: size.width / 2, y: size.height * 0.35)
                for p in Self.pieces {
                    let time = t - p.delay
                    guard time > 0, time < 1.6 else { continue }
                    let x = origin.x + cos(p.angle) * p.speed * time
                    let y = origin.y + sin(p.angle) * p.speed * time + 0.5 * 900 * time * time
                    var c = context
                    c.opacity = max(0, 1 - time / 1.6)
                    c.translateBy(x: x, y: y)
                    c.rotate(by: .radians(p.spin * time))
                    c.fill(Path(roundedRect: CGRect(origin: CGPoint(x: -p.size.width / 2, y: -p.size.height / 2), size: p.size), cornerRadius: 1.5), with: .color(colors[p.colorIndex]))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { _, _ in
            guard !reduceMotion else { return }
            start = .now
            Task {
                try? await Task.sleep(for: .seconds(1.8))
                start = nil
            }
        }
    }
}

/// Deterministic randomness, so the confetti looks the same every time.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
