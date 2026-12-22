import SwiftUI
import UIKit

/// Speak your tasks, over the app's pages (VoiceScreen.tsx). It opens as the whole window, plain: the starry sky listens,
/// the voice spreads over its stars as clouds of light, and what is said comes into focus under it, word by word. At the
/// first pause the sky gets smaller and goes up, and the day itself comes up under it: each thing to do falls out of the
/// stars into its place there, a moment after it was said, while the person talks on. Done, and the screen is gone;
/// whatever is still on its way lands in the list a moment later (SpeakModel). There is no step in between and nothing to
/// confirm: anything to change is changed in the list, like any other task.
///
/// Listening ends with Done, after a long silence, or at a minute, counted down over its last seconds. Near the end of the
/// day's AI tokens it runs only as long as what's left can hear and sort, and once they're used up the screen says when
/// speaking is back and offers a task written by hand. Typing (or pasting) works the same way, and takes over where the
/// device can't listen. The screen makes no sounds of its own; the start and the end of listening are felt.
struct SpeakLayer: View {
    let screen: SpeakScreen
    let room: SpeakRoom

    @Environment(SpeakModel.self) private var speak
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    private var over: Bool { speak.over }
    private var leaving: Bool { speak.stage == .leaving }
    /// Over a page too short to share with the sky, the words and Done stand in one line at its foot.
    private var short: Bool { over && !room.tall }

    var body: some View {
        let step = screen.step(over: over)
        ZStack(alignment: .topLeading) {
            // (with Reduce Motion nothing glides: what stood in the window fades as what stands over the list comes)
            ZStack(alignment: .topLeading) {
                SpeakGround(room: room, over: over)
                    .opacity(leaving ? 0 : 1)
                if step != .type {
                    if !short { sky(step) }
                    words(step)
                    note
                    foot(step)
                }
            }
            .id(reduceMotion && over)
            .transition(.opacity)
            if step == .type { SpeakTyping(screen: screen, room: room, cancel: speak.cancel).opacity(leaving ? 0 : 1) }
            if !over, !leaving, screen.hears, step != .rest { other(step) }
        }
        .frame(width: room.window.width, height: room.window.height, alignment: .topLeading)
        .allowsHitTesting(!leaving)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(over ? [] : .isModal)
        .accessibilityHidden(leaving)
        // Over the list both can be reached, this first.
        .accessibilitySortPriority(1)
        .accessibilityAction(.escape, back)
        .background {
            // (over the list, the keys are the list's while a task is picked there or its words are being written)
            PageKeys(keys: [.escape, .enter], active: step != .type && !leaving && (!over || router.selectedTask == nil && !TypingWatch.shared.active)) {
                $0 == .escape ? back() : next(step)
            }
            .accessibilityHidden(true)
        }
        .sensoryFeedback(.start, trigger: screen.starts)
        .sensoryFeedback(.stop, trigger: screen.stops)
        .onChange(of: status(step), initial: true) { _, status in
            if !status.isEmpty { AccessibilityNotification.Announcement(status).post() }
        }
        .task { await screen.start() }
    }

    // MARK: The sky, and what is said

    /// It opens from its middle. Over the list the circle is smaller (its dots stay as they are) and higher; leaving, it
    /// goes on up as it fades.
    private func sky(_ step: SpeakScreen.Step) -> some View {
        SizedSky(engine: screen.sky, mode: step == .listen ? .voice : step == .rest ? .off : .rest, size: over ? room.small / room.sky : 1)
            .frame(width: room.sky, height: room.sky)
            .position(x: room.middle(over: over), y: over ? room.smallTop + room.small / 2 : room.skyTop + room.sky / 2)
            .offset(y: leaving && over && !reduceMotion ? -40 : 0)
            .opacity(leaving ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The place for what is said, word by word; or for what stands in the way.
    private func words(_ step: SpeakScreen.Step) -> some View {
        let width = room.width(over: over)
        return Group {
            if step == .rest {
                VStack(spacing: 6) {
                    Text(VoiceCopy.usedUp)
                        .font(.token(Tokens.Typography.headline))
                        .foregroundStyle(.ink)
                    Text(VoiceCopy.untilThen)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                }
                .transition(.opacity)
            } else if step == .idle, let problem = screen.problem {
                Text(problem.message)
                    .font(.token(Tokens.Typography.headline))
                    .foregroundStyle(.ink2)
                    .transition(.opacity)
            } else if !screen.words.isEmpty {
                SpokenWords(words: screen.words, lines: over ? room.lines : room.most)
            } else if step == .listen {
                ListeningNote(lost: screen.lost)
            }
        }
        .multilineTextAlignment(.center)
        .animation(Motion.out(), value: step)
        .accessibilityIdentifier("speak.words")
        .padding(.horizontal, 24)
        .frame(width: short ? width - 160 : width)
        .frame(height: short ? SpeakRoom.button : nil)
        // (they move as one piece, whatever each word is doing)
        .geometryGroup()
        .offset(x: short ? room.column.lowerBound : room.middle(over: over) - width / 2,
                y: short ? room.window.height - room.footOver - SpeakRoom.button : over ? room.wordsTop : room.wordsUnder)
        .modifier(GoesAtOnce(leaving: leaving))
        .allowsHitTesting(false)
    }

    /// Time, when it matters, and what keeps the last words from becoming tasks.
    private var note: some View {
        let trouble = over ? speak.trouble : nil
        let width = room.width(over: over)
        return Text(trouble.map(VoiceCopy.sorting) ?? screen.note)
            .font(.token(Tokens.Typography.footnote))
            .monospacedDigit()
            .foregroundStyle(trouble == nil ? .ink3 : .ink2)
            .multilineTextAlignment(.center)
            .accessibilityIdentifier("speak.note")
            .padding(.horizontal, 24)
            .frame(width: width)
            .frame(height: over ? room.window.height - room.footOver - SpeakRoom.button - 10 : nil, alignment: .bottom)
            .offset(x: room.middle(over: over) - width / 2, y: over ? 0 : room.skyTop + room.sky - 6)
            .modifier(GoesAtOnce(leaving: leaving))
            .allowsHitTesting(false)
    }

    // MARK: The buttons

    /// The next step, in the middle, within the thumb's reach. Over the list there is only Done, which glides there from
    /// beside Cancel.
    private func foot(_ step: SpeakScreen.Step) -> some View {
        let width = room.width(over: over)
        return SpeakButtons {
            if !over {
                SpeakStep("Cancel", key: "Esc", identifier: "speak.cancel", action: speak.cancel)
            }
            switch step {
            case .listen, .type:
                if over, speak.trouble != nil {
                    SpeakStep("Try again", identifier: "speak.retry", action: speak.again)
                }
                SpeakStep("Done", key: "↵", primary: true, identifier: "speak.done", action: screen.done)
                    .accessibilityLabel("Done speaking")
                    .accessibilitySortPriority(1)
            case .rest:
                // Speaking is over for today: a task written by hand is the way on.
                SpeakStep("New task", key: "↵", primary: true, identifier: "speak.newTask", action: writeInstead) {
                    Image(systemName: Icon.plus).font(.icon(14))
                }
            case .idle:
                if screen.problem?.settings == true {
                    SpeakStep("Open Settings", key: "↵", primary: true, identifier: "speak.settings", action: openSettings)
                } else {
                    SpeakStep("Speak again", key: "↵", primary: true, identifier: "speak.again", action: screen.listen) {
                        SkyMark()
                    }
                }
            }
        }
        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: speak.trouble)
        .padding(.horizontal, 24)
        .frame(width: width, alignment: short ? .trailing : .center)
        .frame(height: room.window.height - (over ? room.footOver : room.foot), alignment: .bottom)
        .offset(x: short ? room.column.upperBound - width : room.middle(over: over) - width / 2)
        .modifier(GoesAtOnce(leaving: leaving))
    }

    /// The other way of putting tasks in, in the corner: typing, or back to speaking.
    private func other(_ step: SpeakScreen.Step) -> some View {
        Button(step == .type ? "Speak instead" : "Type instead") { screen.type(step != .type) }
            .buttonStyle(SecondaryButtonStyle(compact: true))
            .accessibilityIdentifier("speak.type")
            .padding(.horizontal, 16)
            .padding(.top, room.smallTop + 4)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .transition(.opacity)
    }

    // MARK: Doing

    /// Esc: out of the screen, or, with the list in sight, done (what was said stays).
    private func back() {
        if over { screen.done() } else { speak.cancel() }
    }

    /// Return: the next step.
    private func next(_ step: SpeakScreen.Step) {
        switch step {
        case .listen: screen.done()
        case .rest: writeInstead()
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
        switch step {
        case .listen: "Listening"
        case .idle: screen.problem?.message ?? ""
        case .rest: "\(VoiceCopy.usedUp). \(VoiceCopy.untilThen)"
        case .type: ""
        }
    }
}

/// Before anything is said: "Listening…", and, when nothing has been for a while, an example of what to say.
private struct ListeningNote: View {
    let lost: Bool

    var body: some View {
        VStack(spacing: 6) {
            Text("Listening…")
                .font(.title2)
                .tracking(-0.2)
                .frame(minHeight: SpeakRoom.line)
            if lost {
                Text("“Call the bank tomorrow morning, book the dentist on Friday.”")
                    .font(.token(Tokens.Typography.headline))
                    .transition(.opacity)
            }
        }
        .foregroundStyle(.ink3)
        .animation(Motion.out(Tokens.Motion.fold), value: lost)
        // (a moment later: the first word may be there already)
        .transition(.asymmetric(insertion: .opacity.animation(Motion.out(Tokens.Motion.fold).delay(0.55)), removal: .opacity.animation(Motion.in())))
    }
}

/// The ground everything stands on: the whole window, until the page comes up into it from below. Over the list the sky and
/// the words keep one of their own, which the list goes under softly; so does Done.
private struct SpeakGround: View {
    let room: SpeakRoom
    let over: Bool

    var body: some View {
        let left = room.column.lowerBound
        let width = room.column.upperBound - left
        ZStack(alignment: .topLeading) {
            // Beside the work area: the sidebar comes into sight.
            Color.surface
                .frame(width: left)
                .opacity(over ? 0 : 1)
                .allowsHitTesting(!over)
            // Under Done. (Within its reach nothing behind it answers: a tap beside it never reaches a row it can't see.)
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(stops: [.init(color: .surface, location: 0.4), .init(color: .surface.opacity(0), location: 1)], startPoint: .bottom, endPoint: .top)
                    .frame(height: SpeakRoom.fade)
                    .allowsHitTesting(false)
                    .overlay(alignment: .bottom) {
                        Color.clear.contentShape(Rectangle()).onTapGesture {}
                            .frame(height: room.footOver + SpeakRoom.button)
                    }
            }
            .frame(width: width)
            .offset(x: left)
            // Its lower edge is the page's top: the two move as one.
            VStack(spacing: 0) {
                Color.surface
                    .contentShape(Rectangle())
                    .onTapGesture {}
                LinearGradient(colors: [.surface, .surface.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: SpeakRoom.soft)
                    .allowsHitTesting(false)
            }
            .frame(width: width, height: (over && room.tall ? room.reach : room.window.height + SpeakRoom.soft) + SpeakRoom.soft / 2)
            .opacity(over && !room.tall ? 0 : 1)
            .allowsHitTesting(!over || room.tall)
            .offset(x: left)
        }
        .accessibilityHidden(true)
    }
}

/// The words and the buttons make way at once when the screen leaves.
private struct GoesAtOnce: ViewModifier {
    let leaving: Bool

    func body(content: Content) -> some View {
        content.animation(Motion.out(Tokens.Motion.fast)) { $0.opacity(leaving ? 0 : 1) }
    }
}

/// The sky, its circle as large as the movement around it has it at this moment.
private struct SizedSky: View, Animatable {
    let engine: SkyEngine
    let mode: SkyMode
    var size: Double

    nonisolated var animatableData: Double {
        get { size }
        set { size = newValue }
    }

    var body: some View {
        let _ = engine.follow(size)
        SkyView(engine: engine, mode: mode)
    }
}

// MARK: - The buttons

/// Speak's buttons in a row, or, where large words don't leave them the room, one under another.
struct SpeakButtons<Steps: View>: View {
    @ViewBuilder let steps: Steps

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) { steps }
            VStack(spacing: 10) { steps }
        }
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
        // (what goes is gone before the list has come up to it)
        .transition(.asymmetric(insertion: .opacity, removal: .opacity.animation(Motion.out(Tokens.Motion.press))))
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
