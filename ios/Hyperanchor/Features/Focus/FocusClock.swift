import SwiftUI
import UIKit

/// The focus timer (the web's `useFocusTimer`): optional, for a stretch of focus. It lives in focus itself, because two
/// things show it: the clock in its capsule, and a line that travels round the card in hand. When the time is up it says
/// so for ten seconds, then rests until the next round. The screen stays awake while a round runs, and only then.
/// Leaving focus ends it.
@MainActor @Observable
final class FocusClock {
    /// When the running round started and when it is up; nil at rest.
    private(set) var started: Date?
    private(set) var end: Date? {
        // Nobody touches the phone during a round: left to itself, it would lock long before the time is up.
        didSet { UIApplication.shared.isIdleTimerDisabled = running }
    }
    /// The round just ran out: the bar says so for ten seconds, and the frame stays closed round the card meanwhile.
    private(set) var over = false
    /// The running (or the last) round's length, in seconds.
    private(set) var total: TimeInterval = 25 * 60
    /// How many rounds have run out here: each one is heard and sends out the card's ring once.
    private(set) var rounds = 0
    /// The dial that sets a length of the person's own is open: focus's keys are the dial's meanwhile.
    var dialing = false
    @ObservationIgnored private var waiting: Task<Void, Never>?

    /// How long a minute lasts: a second with `-demo -quickFocus`, so tests and screenshots see a round run out.
    static var minute: TimeInterval = 60

    var running: Bool { end != nil }

    /// The round's length in minutes ("25 minutes are up").
    var minutes: Int { Int((total / Self.minute).rounded()) }

    /// Seconds left of the round at `date`; at rest the whole of the length picked, `minutes`.
    func left(at date: Date, picked minutes: Int) -> TimeInterval {
        guard let end else { return TimeInterval(minutes) * Self.minute }
        return min(total, max(0, end.timeIntervalSince(date)))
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
/// along its edge clockwise, so the frame closes as the time runs out. Both its ends are round, and its head glows a
/// little. Stopped, the line reels back in; when the time is up the closed frame sends out one soft ring. Laid over the
/// deck, as tall as its top card.
struct FocusFuse: View {
    let clock: FocusClock

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let edge = Self.edge(of: geo.size)
            TimelineView(FocusSeconds(start: clock.started)) { context in
                // Where the line is a second from now: it glides there meanwhile, so the frame closes just as the time is
                // up. In the first second (and once stopped) it is quicker: what is left of the last round reels in.
                let gliding = clock.running && clock.share(at: context.date) > 0
                drawing(edge, share: clock.share(at: context.date.addingTimeInterval(1)),
                        glide: reduceMotion ? nil : gliding ? .linear(duration: 1) : Motion.out(0.52))
            }
        }
        .background { if !reduceMotion { FuseRing(rounds: clock.rounds, color: palette.accent) } }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawing(_ edge: Path, share: Double, glide: Animation?) -> some View {
        let running = clock.running
        return ZStack {
            edge
                .trim(from: 0, to: share)
                .stroke(palette.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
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
    }

    /// The card's own edge, down the middle of its hairline, setting off from the middle of its top and going clockwise.
    /// (The system draws a rounded rectangle clockwise from the middle of its right side: so it is drawn lying on its
    /// side here, and stood up.)
    static func edge(of size: CGSize) -> Path {
        FocusCardFace.shape
            .inset(by: 0.5)
            .path(in: CGRect(x: -size.height / 2, y: -size.width / 2, width: size.height, height: size.width))
            .applying(CGAffineTransform(translationX: size.width / 2, y: size.height / 2).rotated(by: -.pi / 2))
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
                view.overlay {
                    Band(spread: 20 * gone).fill(color.opacity(0.45 * (1 - gone)), style: FillStyle(eoFill: true))
                }
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(1, duration: 1.5, timingCurve: .easeOut)
            }
    }

    /// What lies between the card's edge and the same edge `spread` points further out.
    private struct Band: Shape {
        let spread: CGFloat

        func path(in rect: CGRect) -> Path {
            var band = FocusCardFace.shape.path(in: rect)
            band.addPath(FocusCardFace.shape.inset(by: -spread).path(in: rect))
            return band
        }
    }
}
