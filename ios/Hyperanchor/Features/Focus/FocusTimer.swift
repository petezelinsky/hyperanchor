import SwiftUI

/// The timer, open, in the place of the card: how long a round is to be, on the app's own wheel of numbers (`NumberWheel`, one's own at its
/// left end), and Start. While a round runs, what is left of it, five more minutes, and Stop; left alone, that closes by itself. A tap on
/// the clock in the bar opens it. Closed there is nothing of it on the page: the clock in the bar says it all (`FocusSign`). When the time
/// is up the phone taps twice, without a sound.
struct FocusTimer: View {
    let clock: FocusClock

    @Environment(Preferences.self) private var prefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var minutes = 25
    /// The number is being written.
    @State private var writes = false
    /// A round ran when it was last open: it stays so while it fades away, and by then one has begun, or been stopped.
    @State private var runs = false
    /// Touched once more: a look at the time left closes by itself a while after the last touch.
    @State private var touches = 0

    static let usual = [5, 10, 15, 20, 25, 30, 40, 45, 50, 60, 75, 90, 120, 180]
    static let most = 180

    var body: some View {
        ZStack {
            if clock.open {
                stage
                    // (One after the other: the card is gone before the number is there, and the other way round.)
                    .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.18).delay(0.1)),
                                            removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: clock.open) { _, open in if open { opened() } else { closed() } }
        .onChange(of: clock.running) { _, now in if clock.open { runs = now } }
        .onChange(of: clock.rounds) { _, _ in timeIsUp() }
        .onAppear { minutes = prefs.focusMinutes }
        .task(id: touches) {
            // (Someone listening to the screen takes the time they need.)
            guard clock.open, clock.running, !UIAccessibility.isVoiceOverRunning else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled, clock.running { clock.open = false }
        }
    }

    // MARK: Open

    private var stage: some View {
        VStack(spacing: 0) {
            Group { if runs { left } else { length } }
                .frame(maxWidth: 520)
                // (The number stands where the card's words did.)
                .padding(.top, 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            button
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .frame(maxWidth: 420)
        }
        .background { FocusKeys(active: !writes, timer: true, press: key).accessibilityHidden(true) }
        .contentShape(Rectangle())
        .onTapGesture { if writes { writes = false } }
    }

    private var length: some View {
        VStack(spacing: 0) {
            NumberWheel(count: $minutes, usual: Self.usual, least: 1, most: Self.most, name: tr("Timer length"),
                        says: { trn($0, "{n} minute", "{n} minutes") }, ids: ("focus.length", "focus.own"), asked: $writes)
            Text(Self.unit)
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink3)
                .frame(minHeight: 34)
                .accessibilityHidden(true)
        }
    }

    private var left: some View {
        VStack(spacing: 14) {
            TimelineView(FocusSeconds(start: clock.beat)) { context in
                let seconds = max(0, Int((clock.left(at: context.date) - 0.001).rounded(.up)))
                let words = String(format: "%d:%02d", seconds / 60, seconds % 60)
                Text.figures(words, close: -0.03 * 76)
                    .font(.system(size: 76, weight: .light))
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(-seconds)))
                    .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.base), value: words)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tr("Timer"))
                    .accessibilityValue(Self.left(clock.left(at: context.date)))
                    .accessibilityIdentifier("focus.length")
            }
            WordCapsule(word: tr("{n} more min", ["n": num(5)])) { longer(5) }
                .accessibilityIdentifier("focus.timer.longer")
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// The one thing to do: start it, stop it, or be done writing. (Done and Start are one button: it goes up and down with the keyboard.)
    @ViewBuilder
    private var button: some View {
        if runs {
            Button(tr("Stop"), action: stop)
                .buttonStyle(SecondaryButtonStyle(fill: true))
                .accessibilityIdentifier("focus.timer.stop")
        } else {
            Button(writes ? tr("Done") : tr("Start")) { if writes { writes = false } else { start() } }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier(writes ? "focus.length.done" : "focus.timer.start")
        }
    }

    /// "min", as it stands under a number.
    private static var unit: String { tr("{n} min", ["n": ""]).trimmingCharacters(in: .whitespaces) }

    /// "18 minutes left".
    static func left(_ seconds: TimeInterval) -> String {
        trn(max(1, Int((seconds / FocusClock.minute).rounded(.up))), "{n} minute left", "{n} minutes left")
    }

    // MARK: What it does

    private func opened() {
        Haptics.open()
        clock.goPast()
        runs = clock.running
        touches += 1
    }

    private func closed() {
        writes = false
        minutes = prefs.focusMinutes
    }

    private func start() {
        prefs.focusMinutes = minutes
        clock.start(minutes: minutes)
        Haptics.open()
        clock.open = false
    }

    private func stop() {
        clock.stop()
        Haptics.select()
        clock.open = false
    }

    private func longer(_ by: Int) {
        clock.change(left: min(Self.most, Int(clock.minutesLeft(at: .now).rounded(.up)) + by))
        Haptics.select()
        touches += 1
    }

    /// The next of the usual numbers, up or down (from one's own 37 too).
    static func next(_ minutes: Int, up: Bool) -> Int {
        up ? usual.first { $0 > minutes } ?? most : usual.last { $0 < minutes } ?? min(minutes, usual[0])
    }

    /// A key from a keyboard (FocusKeys).
    private func key(_ key: FocusKeys.Key) {
        switch key {
        case .longer: if clock.running { longer(5) } else { minutes = Self.next(minutes, up: true) }
        case .shorter: if !clock.running { minutes = Self.next(minutes, up: false) }
        case .start: if clock.running { clock.open = false } else { start() }
        default: clock.open = false
        }
    }

    private func timeIsUp() {
        clock.open = false
        // Two soft taps, as phones buzz on the web.
        Haptics.done()
        Task {
            try? await Task.sleep(for: .milliseconds(160))
            Haptics.done()
        }
    }
}
