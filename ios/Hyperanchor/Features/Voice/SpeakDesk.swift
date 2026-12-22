import SwiftUI
import UIKit

/// Where Speak's pieces go (VoiceScreen.tsx): which screens hold the sky at their top, and where it sits.
enum SpeakLayout {
    /// The sky at the top with the tasks rising under it needs 500 points of height (the web's 500 px), on an iPhone too:
    /// an iPhone on its side, or a short window, keeps the sky in the middle and only counts the tasks added.
    static func holdsSky(height: CGFloat) -> Bool {
        height >= 500
    }

    /// How far down the sky starts on a screen `screen` points tall (13.8 % of it), and how large it is: 400 points at
    /// most, and as large as leaves room under it for three lines of words above the buttons (whose top is 110 points up
    /// from the bottom, and 16 more to spare: 126 + 96 = 222), and 20 points clear of each side of a `width` wide screen.
    static func sky(screen: CGFloat, width: CGFloat = .infinity) -> (top: CGFloat, side: CGFloat) {
        let top = screen * 0.138
        return (top, max(0, min(400, screen * 0.445, (screen - top - 222) / 1.07, width - 40)))
    }

    /// Beside its tasks the sky is this much smaller (the dots keep their size), and this much of its side higher.
    static let small = 0.54
    static let lift: CGFloat = 0.29
}

/// Speak (VoiceScreen.tsx's sky): the starry sky listens, the voice spreading over its stars as clouds of light, and
/// what is said comes into focus under it, word by word. Once the person stops, clouds drift through the stars while
/// the words are written down and the tasks found; when they are, they are tasks at once: the stars flare, the sky
/// steps up and gets smaller, and the tasks come in right under it as the cards they now are, each with its day. A
/// moment later the screen closes by itself (a tap closes it sooner), and they are in the list. At the foot, one step
/// at a time, in the middle: Cancel and the next step. With today's AI tokens used up the sky dims and New task writes
/// one by hand.
struct SpeakDesk: View {
    @Bindable var model: OldSpeakModel
    let today: DayKey
    let typingBox: AnyView
    let newTask: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.showsKeyHints) private var keyHints
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// An iPad's proportions for the buttons; an iPhone's are a little tighter, so three share its width.
    private var regular: Bool { sizeClass == .regular }
    @Environment(\.openURL) private var openURL
    /// Writing down or finding the tasks has taken long: a way out shows.
    @State private var waited = false
    /// A narrow iPhone (an SE, under 400 points): Cancel is a cross, so the step's two buttons keep their words whole.
    @State private var narrow = false

    /// The step the screen is at: what its buttons are for.
    private enum Step: Hashable { case listen, work, added, type, rest, idle }

    private var working: Bool { model.busy || model.hearing }
    private var step: Step {
        if model.phase == .listening { return .listen }
        if working { return .work }
        if model.tasksUp { return .added }
        if model.typing { return .type }
        return model.resting ? .rest : .idle
    }

    /// The tasks are added and up, under a smaller sky.
    private var lifted: Bool { model.tasksUp }
    private var skyMode: SkyMode { model.skyMode }

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let screen = geo.size.height + insets.top + insets.bottom
            let (skyTop, side) = SpeakLayout.sky(screen: screen, width: geo.size.width + insets.leading + insets.trailing)
            // (measured from the top of the safe area, and the foot from its bottom: with the keyboard up, just clear of it)
            let top = max(16, skyTop - insets.top)
            let foot = max(12, 66 - insets.bottom)
            ZStack(alignment: .top) {
                if model.typing {
                    if !lifted {
                        // Typed tasks take the box's place once they're found.
                        VStack(alignment: .leading, spacing: 0) {
                            typingBox
                            if let problem = model.problem, !model.busy {
                                Text(problem.message)
                                    .font(.token(Tokens.Typography.body))
                                    .foregroundStyle(Color.ink2)
                                    .padding(.top, 12)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: 600)
                        .padding(.horizontal, 24)
                        .padding(.top, top)
                        .padding(.bottom, foot + 60)
                    }
                } else {
                    sky(top: top, side: side)
                    words
                        .padding(.top, top + side * 1.07)
                        .padding(.bottom, foot + 60)
                        .opacity(lifted ? 0 : 1)
                        .animation(.easeOut(duration: 0.25), value: lifted)
                        .accessibilityHidden(lifted)
                }
                if lifted {
                    cards
                        .padding(.top, model.typing ? top : top + side * 0.62)
                        .padding(.bottom, foot + 68)
                }
                footer
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, foot)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) { typeInstead }
            // The tasks are added: nothing is left to do here, and a tap anywhere closes the screen at once.
            .contentShape(Rectangle())
            .onTapGesture { if lifted { model.close() } }
            .onChange(of: geo.size.width, initial: true) { _, width in narrow = width < 400 }
        }
        .task(id: working) {
            waited = false
            guard working else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { waited = true }
        }
        .accessibilityAction(.escape) { model.close() }
    }

    // MARK: The sky

    /// The sky, opening from its middle; beside the tasks smaller (the engine) and higher (here). Under it, time, only
    /// when it matters (few tokens left, then the last seconds counted down).
    private func sky(top: CGFloat, side: CGFloat) -> some View {
        ZStack(alignment: .top) {
            SkyView(engine: model.sky, mode: skyMode, size: lifted ? SpeakLayout.small : 1)
                .frame(width: side, height: side)
                .offset(y: lifted ? -side * SpeakLayout.lift : 0)
                .animation(reduceMotion ? nil : .timingCurve(0.65, 0, 0.15, 1, duration: 0.85), value: lifted)
                .padding(.top, top)
            Text(model.note)
                .font(.token(Tokens.Typography.footnote))
                .monospacedDigit()
                .foregroundStyle(Color.ink3)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, top + side - 6)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .allowsHitTesting(false)
    }

    /// What was said, or what went wrong, or what to say (or, with today's tokens used up, when speaking is back).
    private var words: some View {
        Group {
            if model.resting {
                VStack(spacing: 4) {
                    Text(VoiceCopy.usedUp)
                        .font(.body)
                        .foregroundStyle(Color.ink)
                    Text(VoiceCopy.untilThen)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(Color.ink3)
                }
                .transition(.opacity)
            } else if let problem = model.problem, model.phase != .listening {
                Text(problem.message)
                    .font(.body)
                    .foregroundStyle(Color.ink2)
                    .id(problem.message)
                    .transition(.opacity)
            } else if !model.said.isEmpty || !model.saying.isEmpty {
                SpokenWords(said: model.said, saying: model.saying, quiet: working)
            } else if model.phase == .listening {
                if !model.countingDown {
                    Text("Listening…")
                        .font(.title2)
                        .foregroundStyle(Color.ink3)
                        .modifier(FadeIn(delay: 0.55))
                }
            } else if let hint = model.hint {
                Text(hint.line)
                    .font(.body)
                    .foregroundStyle(Color.ink2)
                    .id(hint.line)
                    .transition(.opacity)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .top)
        .padding(.horizontal, 24)
        .animation(.easeOut(duration: Tokens.Motion.base), value: model.problem?.message)
        .accessibilityIdentifier("speak.words")
    }

    // MARK: The tasks

    /// The tasks just added, right under the sky (or where the typing was), as they lie in their lists.
    private var cards: some View {
        ScrollView {
            VStack(spacing: TaskCard.gap) {
                ForEach(model.added) { task in
                    AddedCard(task: task, day: DraftDays.label(task.date, today: today))
                        .modifier(ComingIn(order: model.fresh[task.id]) { model.fresh[task.id] = nil })
                }
            }
            .frame(maxWidth: 584)
            .padding(.horizontal, TaskCard.margin)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tasks added")
    }

    // MARK: The foot

    /// Type instead (or Speak instead), at the top right. Typing is sorted by the AI too: with today's tokens used up
    /// there's nothing to switch to.
    @ViewBuilder
    private var typeInstead: some View {
        if model.hears, !(model.out && !model.typing), !model.tasksUp {
            VoiceButton(model.typing ? "Speak instead" : "Type instead", variant: .plain, size: .md) { model.type(!model.typing) }
                .tapTarget()
                .disabled(working)
                .padding(.top, 12)
                .padding(.trailing, 16)
                .accessibilityIdentifier("speak.type")
        }
    }

    /// One thing at a time, in the middle; each comes once what it follows is there.
    private var footer: some View {
        let step = step
        // (the buttons wait for what they follow: listening to open, the words to go, the tasks to come in)
        let wait: Double = switch step {
        case .listen: 0.45
        case .work: 0.22
        case .added: 0.75
        default: 0
        }
        let delay = reduceMotion ? 0 : wait
        return HStack(spacing: 10) {
            buttons(step)
        }
        .frame(minHeight: 44)
        .padding(.horizontal, 24)
        .id(step)
        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.4).delay(delay)), removal: .identity))
        .animation(.easeOut(duration: Tokens.Motion.base), value: waited)
    }

    @ViewBuilder
    private func buttons(_ step: Step) -> some View {
        let n = model.count
        switch step {
        case .listen:
            cancel
            VoiceButton(variant: .primary, wide: regular, action: model.stop) {
                HStack(spacing: 8) {
                    Text("Done")
                    if keyHints { KeyHint(key: "↵", tone: .onPrimary) }
                }
            }
            .keyboardShortcut(.return, modifiers: [])
            .accessibilityLabel("Done speaking")
            .accessibilityIdentifier("speak.done")
        case .work:
            Text(model.doing)
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(Color.ink3)
            if waited { cancel.transition(.opacity) }
        case .added:
            AddedNote(count: n)
        case .type:
            cancel
            VoiceButton("Sort into tasks", variant: .primary, wide: regular) { Task { await model.sort(model.text) } }
                .disabled(model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("speak.sort")
        case .rest:
            // Speaking is over for today: a task written by hand is the way on.
            cancel
            VoiceButton(variant: .primary, wide: regular, action: newTask) {
                HStack(spacing: 8) {
                    Image(systemName: Icon.plus).font(.icon(13))
                    Text("New task")
                }
            }
            .accessibilityIdentifier("speak.newTask")
        case .idle:
            cancel
            if let problem = model.problem, problem.settings {
                VoiceButton("Open Settings", variant: .primary, wide: regular) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .accessibilityIdentifier("speak.settings")
            } else {
                let retry = model.problem?.audio != nil || model.problem?.again != nil
                VoiceButton(variant: retry ? .secondary : .primary, wide: regular, action: model.listen) {
                    HStack(spacing: 8) {
                        SkyMark()
                        Text("Speak again")
                    }
                }
                .disabled(model.out || model.starting)
                .wakesSkyMark()
                .accessibilityIdentifier("speak.again")
                if retry {
                    VoiceButton("Try again", variant: .primary, wide: regular, action: model.retry)
                        .accessibilityIdentifier("speak.retry")
                }
            }
        }
    }

    /// Leaves: listening, writing down or finding the tasks stops, and nothing is added.
    private var cancel: some View {
        VoiceButton(variant: .secondary, wide: regular, action: model.close) {
            if narrow {
                Image(systemName: Icon.close).font(.icon(16))
            } else {
                HStack(spacing: 8) {
                    Text("Cancel")
                    if keyHints { KeyHint(key: "Esc", tone: .onSecondary) }
                }
            }
        }
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Cancel")
        .accessibilityIdentifier("speak.cancel")
    }
}

/// Comes in softly a moment after it appears (with Reduce Motion, at once).
struct FadeIn: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.5).delay(delay)) { shown = true } }
    }
}
