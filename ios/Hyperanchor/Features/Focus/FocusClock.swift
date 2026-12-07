import SwiftUI

/// The focus timer (the web's `useFocusTimer`): optional, for a stretch of focus. It lives in focus itself, because two
/// things show it: the clock in the bar, and a line that travels round the card in hand. When the time is up it says so
/// for ten seconds, then rests until the next round. Leaving focus ends it.
@MainActor @Observable
final class FocusClock {
    /// When the running round started and when it is up; nil at rest.
    private(set) var started: Date?
    private(set) var end: Date?
    /// The round just ran out: the bar says so for ten seconds, and the frame stays closed round the card meanwhile.
    private(set) var over = false
    /// The running (or the last) round's length, in seconds.
    private(set) var total: TimeInterval = 25 * 60
    /// How many rounds have run out here: each one is heard and sends out the card's ring once.
    private(set) var rounds = 0
    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// How long a minute lasts: a second with `-demo -quickFocus`, so tests and screenshots see a round run out.
    static var minute: TimeInterval = 60

    var running: Bool { end != nil }

    /// The round's length in minutes ("25 minutes are up").
    var minutes: Int { Int((total / Self.minute).rounded()) }

    /// Seconds left of the round at `date` (the whole length at rest).
    func left(at date: Date) -> TimeInterval {
        guard let end else { return total }
        return max(0, end.timeIntervalSince(date))
    }

    /// How much of the round has gone at `date`: 0 at rest, 1 when it is up.
    func share(at date: Date) -> Double {
        if over { return 1 }
        guard let end, total > 0 else { return 0 }
        return min(1, max(0, 1 - end.timeIntervalSince(date) / total))
    }

    /// Starts a round of `minutes` (another one at once when the last just ran out).
    func start(minutes: Int) {
        let now = Date.now
        total = TimeInterval(minutes) * Self.minute
        started = now
        end = now.addingTimeInterval(total)
        over = false
        waiting?.cancel()
        let end = now.addingTimeInterval(total)
        // The clock it sleeps on keeps going while the phone does: back from the background, a round that ended
        // meanwhile is over at once.
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled, let self, self.end == end else { return }
            self.started = nil
            self.end = nil
            self.over = true
            self.rounds += 1
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self.over = false
        }
    }

    /// Stops the round: there is no pause, the next one starts from the full length.
    func stop() {
        waiting?.cancel()
        waiting = nil
        started = nil
        end = nil
    }
}

/// A moment for every whole second of the running round, counted from its start; at rest, just the one moment.
struct FocusSeconds: TimelineSchedule {
    let start: Date?

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        guard let start else {
            var once: Date? = startDate
            return AnyIterator { defer { once = nil }; return once }
        }
        var next = start.addingTimeInterval(max(0, startDate.timeIntervalSince(start)).rounded(.down))
        return AnyIterator {
            defer { next = next.addingTimeInterval(1) }
            return next
        }
    }
}

/// The timer on the task itself (the web's `Fuse`): a line that sets off from the top of the card in hand and travels
/// round it clockwise, so the frame closes as the time runs out. Its head glows a little. Stopped, the line reels back
/// in; when the time is up the closed frame sends out one soft ring. Laid over the deck, as tall as its top card.
struct FocusFuse: View {
    let clock: FocusClock

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(FocusSeconds(start: clock.started)) { context in
            drawing(share: clock.share(at: context.date))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawing(share: Double) -> some View {
        let running = clock.running
        let edge = FuseEdge()
        // A second at a time while it runs (so it glides); quicker when it's reeled back in. Reduce Motion: in steps.
        let glide: Animation? = reduceMotion ? nil : running ? .linear(duration: 1) : Motion.out(0.52)
        return ZStack {
            edge
                .trim(from: 0, to: share)
                .stroke(palette.accent, style: StrokeStyle(lineWidth: 1.5))
            // The head: a dot with a soft glow round it that breathes, only while it runs.
            ZStack {
                if running, !reduceMotion {
                    edge
                        .trim(from: share, to: min(1, share + 0.0001))
                        .stroke(palette.accent, style: StrokeStyle(lineWidth: 13, lineCap: .round))
                        .phaseAnimator([0.14, 0.32]) { halo, glow in
                            halo.opacity(glow)
                        } animation: { _ in .easeInOut(duration: 1.2) }
                        .transition(.opacity)
                }
                edge
                    .trim(from: share, to: min(1, share + 0.0001))
                    .stroke(palette.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
            }
            .opacity(running ? 1 : 0)
            .animation(Motion.out(Tokens.Motion.base), value: running)
        }
        .animation(glide, value: share)
        .opacity(running || clock.over ? 1 : 0)
        .animation(.easeOut(duration: 0.5), value: running || clock.over)
        .background { if !reduceMotion { FuseRing(rounds: clock.rounds, color: palette.accent) } }
    }
}

/// The card's edge, 0.75 points inside it (the line's middle), starting at the middle of its top and going clockwise.
private struct FuseEdge: Shape {
    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 0.75
        let r = max(0, min(FocusCardFace.radius - inset, rect.width / 2 - inset, rect.height / 2 - inset))
        let (x0, y0, x1, y1) = (rect.minX + inset, rect.minY + inset, rect.maxX - inset, rect.maxY - inset)
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: y0))
        p.addLine(to: CGPoint(x: x1 - r, y: y0))
        p.addArc(center: CGPoint(x: x1 - r, y: y0 + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        p.addLine(to: CGPoint(x: x1, y: y1 - r))
        p.addArc(center: CGPoint(x: x1 - r, y: y1 - r), radius: r, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: x0 + r, y: y1))
        p.addArc(center: CGPoint(x: x0 + r, y: y1 - r), radius: r, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
        p.addLine(to: CGPoint(x: x0, y: y0 + r))
        p.addArc(center: CGPoint(x: x0 + r, y: y0 + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// The soft ring the card sends out when a round is up: a band of the accent from the card's edge outward, 20 points at
/// its widest, fading as it goes (the web's `fuse-over`, 1.5 s).
private struct FuseRing: View {
    let rounds: Int
    let color: Color

    var body: some View {
        Color.clear
            .keyframeAnimator(initialValue: 1.0, trigger: rounds) { view, gone in
                let spread = 20 * gone
                view.overlay {
                    RoundedRectangle(cornerRadius: FocusCardFace.radius + spread, style: .continuous)
                        .strokeBorder(color.opacity(0.45 * (1 - gone)), lineWidth: max(0.01, spread))
                        .padding(-spread)
                }
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(1, duration: 1.5, timingCurve: .easeOut)
            }
    }
}
