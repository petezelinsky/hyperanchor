import SwiftUI
import UIKit

/// Speak your tasks: one still screen for the whole talk, and one movement at its end (VoiceScreen.tsx).
///
/// The starry sky listens: the voice spreads over its stars as clouds of light, and what is said comes into focus under it,
/// word by word, as a calm caption. Nothing on the screen moves to make room for anything. The tasks go into the list
/// behind it as they are said (`SpeakModel`); the line over the buttons says how many are there. After Done the words make
/// way, the sky takes in what was said last, and then its stars settle into the list as the new tasks (`Arrivals`). There
/// is no step in between and nothing to confirm: anything to change is changed in the list, like any other task. Cancel
/// leaves the list as it was.
///
/// Listening ends with Done, after a long silence, or at a minute; before it ends by itself, Done fills up. Near the end of
/// the day's AI tokens it runs only as long as what's left can hear and sort, and once they're used up the screen says when
/// speaking is back and offers a task written by hand. Typing (or pasting) works the same way, and takes over where the
/// device can't listen. The screen makes no sounds of its own; the start and the end of listening are felt.
struct SpeakLayer: View {
    let screen: SpeakScreen
    let window: SpeakWindow

    @Environment(SpeakModel.self) private var speak
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.openURL) private var openURL
    @ScaledMetric(relativeTo: .title2) private var line = SpeakRoom.line
    @ScaledMetric(relativeTo: .footnote) private var countLine = SpeakRoom.countLine
    /// How high the buttons are, the line over them, and the button in the corner.
    @State private var buttons = SpeakRoom.button
    @State private var note: CGFloat = 0
    @State private var corner: CGFloat = 0
    /// How much of the window is in sight over the keyboard.
    @State private var inSight = CGFloat.infinity
    @State private var up = false
    /// VoiceOver goes to the step's next button.
    @AccessibilityFocusState private var onNext: Bool

    /// How long everything takes to come and to make way (seconds). A drawing of its own: the app's shorter motion would
    /// break the calm of it.
    private enum Takes {
        static let ground = 0.46
        /// The words and the buttons, after Done.
        static let clear = 0.34
        /// The page comes into sight a little after the stars set off, so that they gather on empty ground.
        static let pageAfter = 0.34, page = 0.8
        /// The way out when there is nothing to show in the list.
        static let leaveAfter = 0.08, leave = 0.38
        static let sky = 0.32
        static let sorting = 0.38
        static let foot = 0.4, footAfter = 0.45
    }

    /// The corner's button is this far under the status bar.
    private static let cornerTop: CGFloat = 4

    /// What gives its place to something else goes out quickly, while that comes in.
    private static let makesWay = AnyTransition.asymmetric(insertion: .identity, removal: .opacity.animation(Motion.in()))

    var body: some View {
        let room = SpeakRoom(window: window.size, insets: window.insets, line: line, countLine: countLine, buttons: buttons)
        let step = screen.step
        ZStack(alignment: .topLeading) {
            ground
            sky(room, step)
            Group {
                if step == .type {
                    SpeakTyping(screen: screen, top: max(room.typingTop, window.insets.top + Self.cornerTop + corner + 8),
                                height: min(inSight, window.size.height))
                        .modifier(FadesIn(takes: Takes.foot))
                        .transition(Self.makesWay)
                } else {
                    ZStack {
                        talk(room, step)
                            // (there again after Done, all of it is new at once: nothing of before is left to fade out)
                            .id(screen.returns)
                            .transition(.identity)
                    }
                    .transition(Self.makesWay)
                }
                if screen.hears, step == .type || !screen.out { other(step) }
            }
            .animation(.easeInOut(duration: Takes.clear)) { $0.opacity(there ? 1 : 0) }
            .allowsHitTesting(there)
            .outOfReach(!there)
            sorting(room)
        }
        .frame(width: window.size.width, height: window.size.height, alignment: .topLeading)
        // (it stands in the window's corner, however much of it the keyboard takes)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        // (after Done the keyboard goes, and what was typed fades out as it stands)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if there { inSight = $0 } }
        .allowsHitTesting(speak.covers)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(speak.covers ? .isModal : [])
        .outOfReach(!speak.covers)
        .accessibilityAction(.escape, back)
        .background {
            PageKeys(keys: [.escape, .enter], active: speak.covers && !(there && step == .type), holds: true) {
                if $0 == .escape { back() } else if there { next(step) }
            }
            // (it lies over the whole page, which has to be reached through it once it is there again)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .sensoryFeedback(.start, trigger: screen.starts)
        .sensoryFeedback(.stop, trigger: screen.stops)
        .onChange(of: status(step), initial: true) { _, status in
            if !status.isEmpty { AccessibilityNotification.Announcement(status).post() }
        }
        .onChange(of: step, initial: true) { onNext = step != .type }
        .task { await screen.start() }
    }

    /// The talk is on: after Done everything but the sky makes way.
    private var there: Bool { speak.stage == .sky }

    // MARK: The ground, and the sky

    private var ground: some View {
        let whole = up && speak.covers
        let way: Animation = whole ? .easeOut(duration: Takes.ground)
            : speak.stage == .landing ? .easeInOut(duration: Takes.page).delay(Takes.pageAfter) : .easeInOut(duration: Takes.leave).delay(Takes.leaveAfter)
        return Color.surface
            .opacity(whole ? 1 : 0)
            .animation(Motion.choose(way, reduceMotion: reduceMotion), value: whole)
            .onAppear { up = true }
            .accessibilityHidden(true)
    }

    /// It opens from its middle, and stands there until its stars go into the list.
    private func sky(_ room: SpeakRoom, _ step: SpeakScreen.Step) -> some View {
        SkyView(engine: screen.sky, mode: !there ? .think : step == .listen ? .voice : step == .rest ? .off : .rest,
                shown: speak.stage != .leaving && !(there && step == .type))
            .frame(width: room.sky, height: room.sky)
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { screen.corner = $0 }
            .opacity(speak.covers ? 1 : 0)
            .animation(Motion.choose(.easeInOut(duration: Takes.sky), reduceMotion: reduceMotion), value: speak.covers)
            // (its stars are on their way: from here on they are drawn over the page)
            .opacity(speak.arrivals.flight == nil ? 1 : 0)
            .offset(x: (room.window.width - room.sky) / 2, y: room.skyTop)
            .allowsHitTesting(false)
    }

    // MARK: What is said

    private func talk(_ room: SpeakRoom, _ step: SpeakScreen.Step) -> some View {
        ZStack(alignment: .topLeading) {
            said(room, step)
            count(room)
            foot(room, step)
        }
    }

    /// The place for what is said, word by word; or for what stands in the way.
    private func said(_ room: SpeakRoom, _ step: SpeakScreen.Step) -> some View {
        ZStack(alignment: .top) {
            if step == .listen {
                ZStack(alignment: .top) {
                    if screen.words.isEmpty {
                        ListeningNote(lost: screen.lost, line: room.line)
                            .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.26))))
                    }
                    SpokenWords(words: screen.words, lines: room.lines(over: note), line: room.line)
                }
                .transition(Self.makesWay)
            } else if step == .rest, speak.trouble != .notConfigured {
                VStack(spacing: 6) {
                    Text(VoiceCopy.usedUp)
                        .font(.token(Tokens.Typography.headline))
                        .foregroundStyle(.ink)
                    Text(VoiceCopy.untilThen)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                }
                .modifier(FadesIn())
                .transition(Self.makesWay)
            } else if let message = screen.message {
                Text(message)
                    .font(.token(Tokens.Typography.headline))
                    .foregroundStyle(.ink2)
                    .modifier(FadesIn())
                    .id(message)
                    .transition(Self.makesWay)
            }
        }
        .multilineTextAlignment(.center)
        // (words as large as they get stay above the buttons)
        .minimumScaleFactor(0.5)
        .frame(maxWidth: .infinity, maxHeight: room.words, alignment: .top)
        .padding(.horizontal, 24)
        .frame(maxWidth: 688)
        .frame(width: room.window.width)
        .offset(y: room.wordsTop)
        .allowsHitTesting(false)
    }

    private func count(_ room: SpeakRoom) -> some View {
        SpeakLine(text: screen.line, strong: speak.trouble != nil)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { note = $0 }
            .padding(.horizontal, 24)
            .frame(width: room.window.width, height: room.window.height - room.count, alignment: .bottom)
            .allowsHitTesting(false)
    }

    /// After Done, in the words' place, for as long as it takes.
    private func sorting(_ room: SpeakRoom) -> some View {
        Text("Sorting…")
            .font(.title2)
            .kerning(WordSetting.kerning)
            .foregroundStyle(.ink3)
            .frame(width: room.window.width, height: room.line)
            .opacity(speak.sorting ? 1 : 0)
            .animation(.easeInOut(duration: Takes.sorting), value: speak.sorting)
            .offset(y: room.wordsTop)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: The buttons

    /// Cancel, and the next step, in the middle, within the thumb's reach.
    private func foot(_ room: SpeakRoom, _ step: SpeakScreen.Step) -> some View {
        ZStack(alignment: .bottom) {
            SpeakButtons {
                SpeakStep("Cancel", key: "Esc", identifier: "speak.cancel", action: speak.cancel)
                next(for: step).accessibilityFocused($onNext)
            }
            .padding(.horizontal, 24)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttons = max(SpeakRoom.button, $0) }
            .modifier(FadesIn(takes: Takes.foot, after: step != .listen || reduceMotion || voiceOver ? 0 : Takes.footAfter))
            .id(step)
            .transition(Self.makesWay)
        }
        .frame(width: room.window.width, height: room.window.height - room.buttons, alignment: .bottom)
    }

    @ViewBuilder
    private func next(for step: SpeakScreen.Step) -> some View {
        switch step {
        case .listen, .type:
            SpeakStep("Done", key: "↵", primary: true, identifier: "speak.done", action: screen.done)
                .accessibilityLabel("Done speaking")
                .overlay { Filling(over: screen.ending) }
        case .rest:
            // Speaking is over for today: a task written by hand is the way on.
            SpeakStep("New task", key: "↵", primary: true, identifier: "speak.newTask", action: writeInstead) {
                Image(systemName: Icon.plus).font(.icon(14))
            }
        case .held:
            // What was said couldn't get through: it is kept.
            SpeakStep("Try again", key: "↵", primary: true, identifier: "speak.retry", action: speak.again)
        case .idle:
            if screen.problem?.settings == true {
                SpeakStep("Open Settings", key: "↵", primary: true, identifier: "speak.settings", action: openSettings)
            } else {
                SpeakStep("Speak again", key: "↵", primary: true, identifier: "speak.again", action: screen.listen) {
                    SkyMark()
                }
                .wakesSkyMark()
            }
        }
    }

    /// The other way of putting tasks in, in the corner: typing, or back to speaking.
    private func other(_ step: SpeakScreen.Step) -> some View {
        Button(step == .type ? "Speak instead" : "Type instead") { screen.type(step != .type) }
            .buttonStyle(SecondaryButtonStyle(compact: true))
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .accessibilityIdentifier("speak.type")
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { corner = $0 }
            .modifier(FadesIn(takes: Takes.foot, after: voiceOver ? 0 : Takes.footAfter))
            .padding(.trailing, window.insets.trailing + 16)
            .padding(.top, window.insets.top + Self.cornerTop)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: Doing

    /// Esc: out of the screen; after Done, on to the list without waiting any longer.
    private func back() {
        if there { speak.cancel() } else { speak.hurry() }
    }

    /// Return: the next step.
    private func next(_ step: SpeakScreen.Step) {
        switch step {
        case .listen: screen.done()
        case .rest: writeInstead()
        case .held: speak.again()
        case .idle: if screen.problem?.settings == true { openSettings() } else { screen.listen() }
        case .type: break
        }
    }

    /// Today's tokens are used up: the screen gives way to a task written by hand, as N would open it.
    private func writeInstead() {
        speak.cancel()
        router.newTask()
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
    }

    /// For VoiceOver: the state the screen is in, without reading every word as it is heard. (Nothing is said aloud while it
    /// listens but its start: the microphone would hear that too.)
    private func status(_ step: SpeakScreen.Step) -> String {
        if speak.stage == .settling { return "Sorting…" }
        guard there else { return "" }
        if step == .rest, speak.trouble != .notConfigured { return "\(VoiceCopy.usedUp). \(VoiceCopy.untilThen)" }
        return screen.message ?? (step == .listen ? "Listening" : "")
    }
}

/// Before anything is said: "Listening…", and, when nothing has been for a while, an example of what to say.
private struct ListeningNote: View {
    let lost: Bool
    let line: CGFloat

    var body: some View {
        VStack(spacing: 6) {
            Text("Listening…")
                .font(.title2)
                .kerning(WordSetting.kerning)
                .frame(height: line)
                // (a moment later: the first word may be there already)
                .modifier(FadesIn(takes: 0.6, after: 0.6))
            if lost {
                Text("“Call the bank tomorrow morning, book the dentist on Friday.”")
                    .font(.token(Tokens.Typography.headline))
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.ink3)
        .animation(.easeInOut(duration: 0.6), value: lost)
    }
}

/// A small line whose words change softly: the new ones come in as the old ones go out, in the same place (Line.tsx).
struct SpeakLine: View {
    let text: String
    var strong = false

    var body: some View {
        ZStack(alignment: .bottom) {
            if !text.isEmpty {
                Text(text)
                    .foregroundStyle(strong ? .ink2 : .ink3)
                    .accessibilityIdentifier("speak.note")
                    .id(text)
                    .transition(.opacity)
            }
        }
        .font(.token(Tokens.Typography.footnote))
        .monospacedDigit()
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .animation(.easeInOut(duration: 0.42), value: text)
    }
}

/// Listening is about to end by itself: Done fills up until then; a word, and it runs back.
private struct Filling: View {
    /// How long until it ends (nil: it isn't about to).
    let over: TimeInterval?

    var body: some View {
        Rectangle()
            .fill(Color.surface.opacity(0.25))
            .scaleEffect(x: over == nil ? 0 : 1, anchor: .leading)
            .animation(over.map { .linear(duration: $0) } ?? .easeOut(duration: 0.32), value: over)
            .clipShape(Capsule())
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// What is new on the screen comes into sight softly, `after` so many seconds.
private struct FadesIn: ViewModifier {
    var takes = 0.42
    var after = 0.0
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: takes).delay(after)) { shown = true } }
    }
}

// MARK: - The buttons

/// Speak's buttons in a row, or, where large words don't leave them the room, one under another. Like the bar under the
/// day they grow with the text only so far: the room goes to what is said.
struct SpeakButtons<Steps: View>: View {
    @ViewBuilder let steps: Steps

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { steps }
            VStack(spacing: 10) { steps }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// One of them: a capsule of the app's own family, black for the next step, with its key where there is a keyboard.
struct SpeakStep<Sign: View>: View {
    let title: String
    let key: String?
    let primary: Bool
    let identifier: String
    let action: () -> Void
    let sign: Sign

    @Environment(\.showsKeyHints) private var keyHints

    init(_ title: String, key: String? = nil, primary: Bool = false, identifier: String, action: @escaping () -> Void,
         @ViewBuilder sign: () -> Sign = { EmptyView() }) {
        self.title = title
        self.key = key
        self.primary = primary
        self.identifier = identifier
        self.action = action
        self.sign = sign()
    }

    var body: some View {
        Group {
            if primary {
                button.buttonStyle(PrimaryButtonStyle())
            } else {
                button.buttonStyle(SecondaryButtonStyle(fill: true))
            }
        }
        // (as wide as its words, and no narrower than its neighbor)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityIdentifier(identifier)
    }

    private var button: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                sign
                Text(title)
                if keyHints, let key { KeyHint(key: key, tone: primary ? .onPrimary : .onSecondary) }
            }
            .frame(minWidth: 76)
        }
    }
}
