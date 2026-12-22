import SwiftUI
import UIKit

/// The timer in focus's bar (the web's `TimerControl`): a pill with a strip of tape, a tick for every second under a
/// needle, and the time in figures. One tap starts it, another stops it, and the chevron beside it picks its length
/// (remembered, and shown at once): one of a few on offer, or one of the person's own, set on a dial (`LengthDial`).
/// While it runs the tape slides under the needle, a tick a second, and each figure rolls over as it changes. When the
/// time is up a soft chime plays (if Settings allows sounds) and the phone taps twice; for ten seconds the pill says so,
/// and a tap on it starts another round. On iPhone it stands under the card, in a capsule of glass as tall as the app's
/// other controls (44 points), its figures larger.
struct FocusTimer: View {
    /// The lengths offered, in minutes (the web's `FOCUS_MINUTES`).
    static let lengths = [5, 10, 15, 25, 45, 60]

    let clock: FocusClock
    /// A phone's bar (420 points or less): the time being up is said short.
    var short = false
    /// A very narrow bar (350 points or less): no tape.
    var bare = false
    /// Under the card (iPhone): glass, 44 points tall, the figures larger.
    var prominent = false

    @Environment(Preferences.self) private var prefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.palette) private var palette

    /// The length picked.
    private var minutes: Int { prefs.focusMinutes }
    /// The pill's height: 44 points under the card, as the app's other controls are; 36 in a phone's bar, 32 on iPad.
    private var frameHeight: CGFloat { prominent ? 44 : sizeClass == .compact ? 36 : 32 }

    var body: some View {
        @Bindable var prefs = prefs
        Group {
            if clock.over { overButton } else { control }
        }
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: clock.over)
        .onChange(of: clock.rounds) { _, _ in timeIsUp() }
        .sheet(isPresented: dial(sheet: true)) {
            LengthDialSheet(minutes: $prefs.focusMinutes, start: start)
        }
        .popover(isPresented: dial(sheet: false), arrowEdge: .top) {
            LengthDial(minutes: $prefs.focusMinutes, start: start)
                .padding(16)
                .frame(width: 300)
                .modifier(PopoverSurface())
                .presentationCompactAdaptation(.popover)
        }
    }

    /// Whether the dial is open: on iPhone in a sheet, on iPad in a popover.
    private func dial(sheet: Bool) -> Binding<Bool> {
        Binding(get: { clock.dialing && sheet == (sizeClass == .compact) }, set: { clock.dialing = $0 })
    }

    /// At rest: the pale tape and the full length, then the chevron; running: the moving tape and the time left.
    private var control: some View {
        HStack(spacing: 0) {
            timeButton
            if !clock.running {
                Rectangle()
                    .fill(prominent ? .ink4 : .line2)
                    .frame(width: 1, height: prominent ? 18 : frameHeight)
                    .transition(.opacity)
                lengthMenu
                    .transition(.opacity)
            }
        }
        .background { surface }
        .fixedSize()
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: clock.running)
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.base), value: minutes)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Timer")
    }

    /// White with a hairline in the bar; glass under the card.
    @ViewBuilder
    private var surface: some View {
        if prominent {
            Color.clear
                .frame(height: frameHeight)
                .glassSurface(Capsule(), interactive: false)
        } else {
            Capsule().fill(.surface).frame(height: frameHeight)
                .overlay { Capsule().strokeBorder(.line2, lineWidth: 1).frame(height: frameHeight) }
        }
    }

    /// The tape and the time (at rest, the length picked): one tap starts the round, another stops it.
    private var timeButton: some View {
        let running = clock.running
        return Button {
            if running { stop() } else { start() }
        } label: {
            HStack(spacing: 10) {
                if !bare { FocusTape(running: running, since: clock.started) }
                TimelineView(FocusSeconds(start: clock.started)) { context in
                    FocusFigures(seconds: seconds(at: context.date), size: prominent ? 17 : 15)
                        .accessibilityLabel(spoken(at: context.date))
                }
            }
            .padding(.leading, prominent ? 16 : 12)
            .padding(.trailing, running ? (prominent ? 18 : 14) : 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("focus.timer")
    }

    /// The chevron: the timer's length (picking one doesn't start it).
    private var lengthMenu: some View {
        Menu {
            Section("Timer") {
                ForEach(Self.lengths, id: \.self) { length in
                    Toggle("\(length) min", isOn: Binding(get: { minutes == length }, set: { if $0 { prefs.focusMinutes = length } }))
                }
            }
            Section {
                Toggle(Self.own(minutes), isOn: Binding(get: { !Self.lengths.contains(minutes) }, set: { _ in clock.dialing = true }))
            }
        } label: {
            Image(systemName: "chevron.down")
                .font(.icon(10))
                .foregroundStyle(.ink2)
                .frame(width: 32)
                .frame(minHeight: 44)
                // The cell is narrow; its taps reach 44 points across: past the pill to the edge of the screen, and a
                // little over the line that parts it from the time.
                .padding(.leading, 4)
                .padding(.trailing, sizeClass == .compact ? 8 : 12)
                .contentShape(Rectangle())
                .padding(.leading, -4)
                .padding(.trailing, sizeClass == .compact ? -8 : -12)
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Timer length: \(Dates.plural(minutes, "minute")). Change")
        .accessibilityIdentifier("focus.timerLength")
    }

    /// "25 minutes are up" ("Time’s up" on a phone): one tap starts another round of the same length.
    private var overButton: some View {
        Button(action: start) {
            HStack(spacing: 8) {
                Circle()
                    .fill(palette.accent)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(short ? "Time’s up" : Self.up(clock.minutes))
                    .lineLimit(1)
                    // Short of room at the largest text sizes: a little smaller rather than cut off.
                    .minimumScaleFactor(0.75)
            }
            .font(prominent ? .callout.weight(.medium) : .footnote.weight(.medium))
            .foregroundStyle(.ink)
            .padding(.leading, prominent ? 16 : 12)
            .padding(.trailing, prominent ? 18 : 14)
            .frame(height: frameHeight)
            .background { surface }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.94)))
        .accessibilityLabel("\(Self.up(clock.minutes)). Start another round")
        .accessibilityIdentifier("focus.timer")
    }

    /// Whole seconds, as the clock shows them.
    private func seconds(at date: Date) -> Int {
        max(0, Int((clock.left(at: date, picked: minutes) - 0.001).rounded(.up)))
    }

    /// "Stop the timer, 24 minutes left" / "Start the timer: 25 minutes".
    private func spoken(at date: Date) -> String {
        guard clock.running else { return "Start the timer: \(Dates.plural(minutes, "minute"))" }
        let left = max(1, Int((clock.left(at: date, picked: minutes) / FocusClock.minute).rounded(.up)))
        return "Stop the timer, \(Dates.plural(left, "minute")) left"
    }

    /// The menu's last line: a length of the person's own; once set, it is named here (and ticked).
    static func own(_ minutes: Int) -> String {
        lengths.contains(minutes) ? "Custom…" : "Custom: \(minutes) min"
    }

    /// "25 minutes are up".
    static func up(_ minutes: Int) -> String {
        "\(Dates.plural(minutes, "minute")) \(minutes == 1 ? "is" : "are") up"
    }

    /// Starts a round of the length picked, from the pill or from the dial (which closes). The clock comes first: the
    /// chime is made meanwhile, out of the tap's way.
    private func start() {
        clock.start(minutes: minutes)
        clock.dialing = false
        Haptics.open()
        if prefs.sounds { Chime.shared.prepare() }
    }

    private func stop() {
        clock.stop()
        Haptics.select()
    }

    private func timeIsUp() {
        if prefs.sounds { Chime.shared.play() }
        // Two soft taps, as phones buzz on the web.
        Haptics.done()
        Task {
            try? await Task.sleep(for: .milliseconds(160))
            Haptics.done()
        }
        UIAccessibility.post(notification: .announcement, argument: Self.up(clock.minutes))
    }
}

/// The time in figures, "24:59": each figure rolls over as it changes, the new one coming up from below as the old one
/// leaves upward; the colon quieter.
private struct FocusFigures: View {
    let seconds: Int
    var size: CGFloat = 15
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let minutes = Text(verbatim: "\(seconds / 60)")
        let colon = Text(verbatim: ":").foregroundStyle(.ink3)
        let rest = Text(verbatim: String(format: "%02d", seconds % 60))
        Text("\(minutes)\(colon)\(rest)")
            .font(.system(size: size, weight: .semibold))
            .tracking(-0.01 * size)
            .monospacedDigit()
            .foregroundStyle(.ink)
            .contentTransition(reduceMotion ? .identity : .numericText(countsDown: false))
            .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.base), value: seconds)
    }
}

/// The tape: ticks five points apart, every fifth one taller, under a needle. Running, it moves a tick a second (so the
/// strip repeats every five); at rest it lies still and pale. Reduce Motion: it doesn't travel.
private struct FocusTape: View {
    let running: Bool
    let since: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.palette) private var palette

    var body: some View {
        let moves = running && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moves)) { context in
            let shift = moves ? (context.date.timeIntervalSince(since ?? context.date) * 5).truncatingRemainder(dividingBy: 25) : 0
            Canvas { canvas, size in
                let mid = size.height / 2
                var k = 0
                var x = 1 - shift
                while x < size.width + 1 {
                    let major = k % 5 == 0
                    let tall: CGFloat = major ? 10 : 5
                    canvas.fill(Path(CGRect(x: x, y: mid - tall / 2, width: 1, height: tall)),
                                with: .color(major ? Color.ink : Color.ink.opacity(0.34)))
                    k += 1
                    x += 5
                }
            }
        }
        .mask {
            LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.26),
                                   .init(color: .black, location: 0.74), .init(color: .clear, location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }
        .opacity(running ? 1 : 0.45)
        .overlay {
            Capsule()
                .fill(running ? palette.accent : Color.ink3)
                .frame(width: 2, height: 16)
        }
        .frame(width: 52, height: 14)
        .animation(Motion.out(Tokens.Motion.move), value: running)
        .accessibilityHidden(true)
    }
}
