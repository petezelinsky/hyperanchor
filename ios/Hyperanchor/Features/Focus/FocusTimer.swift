import AVFoundation
import SwiftUI
import UIKit

/// The timer in focus's bar (the web's `TimerControl`): a pill with a strip of tape, a tick for every second under a
/// needle, and the time in figures. One tap starts it, another stops it, and the chevron beside it picks its length
/// (remembered). While it runs the tape slides under the needle, a tick a second, and each figure rolls over as it
/// changes. When the time is up a soft chime plays (if Settings allows sounds) and the phone taps twice; for ten seconds
/// the pill says so, and a tap on it starts another round. On iPhone it stands under the card, in a capsule of glass as
/// tall as the app's other controls (44 points), its figures larger.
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

    private var minutes: Int { prefs.focusMinutes }
    /// Rounds started and stopped here, felt as iOS feels an activity starting and stopping.
    @State private var rounds = 0
    @State private var stops = 0
    /// The pill's height: 44 points under the card, as the app's other controls are; 36 in a phone's bar, 32 on iPad.
    private var frameHeight: CGFloat { prominent ? 44 : sizeClass == .compact ? 36 : 32 }

    var body: some View {
        Group {
            if clock.over { overButton } else { control }
        }
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: clock.over)
        .onChange(of: clock.rounds) { _, _ in timeIsUp() }
        .sensoryFeedback(.start, trigger: rounds)
        .sensoryFeedback(.stop, trigger: stops)
    }

    /// At rest: the pale tape and the full length, then the chevron; running: the moving tape and the time left.
    private var control: some View {
        HStack(spacing: 0) {
            timeButton
            if !clock.running {
                Rectangle()
                    .fill(.line2)
                    .frame(width: 1, height: prominent ? 20 : frameHeight)
                    .transition(.opacity)
                lengthMenu
                    .transition(.opacity)
            }
        }
        .background { surface }
        .fixedSize()
        .animation(reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.fast), value: clock.running)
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

    /// The tape and the time: one tap starts the round, another stops it.
    private var timeButton: some View {
        let running = clock.running
        return Button {
            if running { stop() } else { start() }
        } label: {
            HStack(spacing: 10) {
                if !bare { FocusTape(running: running, since: clock.started) }
                TimelineView(FocusSeconds(start: clock.started)) { context in
                    FocusFigures(seconds: wholeSeconds(left: clock.left(at: context.date)), size: prominent ? 17 : 15)
                }
            }
            .padding(.leading, prominent ? 16 : 12)
            .padding(.trailing, running ? (prominent ? 18 : 14) : 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(timeLabel)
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
        .accessibilityLabel("Timer length: \(minutes) minutes. Change")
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
                Text(short ? "Time’s up" : "\(minutes) minutes are up")
                    .lineLimit(1)
                    // Short of room at the largest text sizes: a little smaller rather than cut off.
                    .minimumScaleFactor(0.75)
            }
            .font(.footnote.weight(.medium))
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
        .accessibilityLabel("\(clock.minutes) minutes are up. Start another round")
        .accessibilityIdentifier("focus.timer")
    }

    /// Whole seconds left, as the clock shows them.
    private func wholeSeconds(left: TimeInterval) -> Int {
        min(max(0, Int((left - 0.001).rounded(.up))), Int(clock.total.rounded()))
    }

    /// "Stop the timer, 24 minutes left" / "Start a 25-minute timer".
    private var timeLabel: String {
        guard clock.running else { return "Start a \(minutes)-minute timer" }
        let left = max(1, Int((clock.left(at: .now) / FocusClock.minute).rounded(.up)))
        return "Stop the timer, \(Dates.plural(left, "minute")) left"
    }

    private func start() {
        // Ready before it's needed, so the chime plays the moment the time is up.
        if prefs.sounds { Chime.shared.prepare() }
        clock.start(minutes: minutes)
        rounds += 1
    }

    private func stop() {
        clock.stop()
        stops += 1
    }

    private func timeIsUp() {
        if prefs.sounds { Chime.shared.play() }
        // Two soft taps, as phones buzz on the web.
        let tap = UIImpactFeedbackGenerator(style: .soft)
        tap.impactOccurred(intensity: 0.9)
        Task {
            try? await Task.sleep(for: .milliseconds(160))
            tap.impactOccurred(intensity: 0.9)
        }
        UIAccessibility.post(notification: .announcement, argument: "\(clock.minutes) minutes are up")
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
            .accessibilityHidden(true)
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

/// The chime when the focus timer is up, made on the spot as the web makes it (voice/sound.ts): three unhurried drops,
/// each a little lower — sines whose pitch glides down, with a quick rise and a soft tail. It mixes with whatever else
/// is playing and stays silent when the ring switch is set to silent.
@MainActor
final class Chime {
    static let shared = Chime()

    private var player: AVAudioPlayer?

    /// Makes the sound ready to play at once.
    func prepare() {
        guard player == nil else { return }
        player = try? AVAudioPlayer(data: Self.sound, fileTypeHint: AVFileType.wav.rawValue)
        player?.prepareToPlay()
    }

    func play() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            // No sound on this device just now: the timer still says the time is up.
        }
        prepare()
        player?.currentTime = 0
        player?.play()
    }

    /// The three drops as a 16-bit mono WAV: 880 → 784 Hz, then 784 → 659 Hz a third of a second later, then 659 → 523 Hz.
    private static let sound: Data = {
        let rate = 44_100.0
        let drops: [(from: Double, to: Double, at: Double, gain: Double, tail: Double)] = [
            (880, 784, 0, 0.09, 0.9),
            (784, 659, 0.34, 0.08, 0.9),
            (659, 523, 0.68, 0.075, 1.3),
        ]
        let glide = 0.06
        let rise = 0.014
        // Phones play quieter than computers: the same shape, a little louder.
        let boost = 1.8
        var samples = [Double](repeating: 0, count: Int((0.02 + 0.68 + 1.3 + 0.06) * rate))
        for drop in drops {
            let first = Int((0.02 + drop.at) * rate)
            let count = Int((drop.tail + 0.05) * rate)
            var phase = 0.0
            for n in 0..<count where first + n < samples.count {
                let t = Double(n) / rate
                let frequency = t < glide ? drop.from * pow(drop.to / drop.from, t / glide) : drop.to
                phase += 2 * .pi * frequency / rate
                let gain = t < rise
                    ? 0.0001 * pow(drop.gain / 0.0001, t / rise)
                    : t < drop.tail ? drop.gain * pow(0.0001 / drop.gain, (t - rise) / (drop.tail - rise)) : 0
                samples[first + n] += sin(phase) * gain * boost
            }
        }
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        append(UInt32(16))
        append(UInt16(1)) // PCM
        append(UInt16(1)) // mono
        append(UInt32(rate))
        append(UInt32(rate) * 2)
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(bytes)
        for sample in samples { append(Int16(max(-1, min(1, sample)) * 32_767)) }
        return data
    }()
}
