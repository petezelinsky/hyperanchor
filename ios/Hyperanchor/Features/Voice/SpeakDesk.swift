import SwiftUI
import UIKit

/// Where Speak's pieces go (VoiceScreen.tsx): which screens hold the sky, how much the phone's sheet may take, and where
/// the sky sits.
enum SpeakLayout {
    /// The sky needs 500 points of height (the web's 500 px), on an iPhone too: an iPhone on its side, or a short window,
    /// keeps the sphere.
    static func holdsSky(height: CGFloat) -> Bool {
        height >= 500
    }

    /// The most the phone's sheet takes of a screen `screen` points tall (the web's `max(50dvh, min(100dvh - 140px,
    /// 280px))`): half, unless half is too little for two tasks (an iPhone on its side).
    static func sheetLimit(screen: CGFloat) -> CGFloat {
        max(screen / 2, min(screen - 140, 280))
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

/// Speak (VoiceScreen.tsx's sky): the starry sky listens, the voice spreading over its stars as clouds
/// of light, and what was said comes in under it. Once the person stops, clouds drift through the stars while the words
/// are written down and the tasks found; when they are, the stars flare, the sky steps up and gets smaller, and the tasks
/// come in right under it, each a card to reword, move to another day or leave out. At the foot, one step at a time, in
/// the middle: Cancel and the next step. With today's AI tokens used up the sky dims and New task writes one by hand.
struct SpeakDesk: View {
    @Bindable var model: SpeakModel
    let today: DayKey
    let typingBox: AnyView
    let add: () -> Void
    let newTask: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.showsKeyHints) private var keyHints
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// An iPad's proportions for the buttons; an iPhone's are a little tighter, so three share its width.
    private var regular: Bool { sizeClass == .regular }
    @Environment(\.openURL) private var openURL
    @FocusState private var field: DraftField?
    /// Writing down or finding the tasks has taken long: a way out shows.
    @State private var waited = false
    /// A narrow iPhone (an SE, under 400 points): Cancel is a cross, so the step's two buttons keep their words whole.
    @State private var narrow = false

    /// The step the screen is at: what its buttons are for.
    private enum Step: Hashable { case ask, listen, work, act, type, rest, idle }

    private var working: Bool { model.busy || model.hearing }
    private var step: Step {
        if model.confirming { return .ask }
        if model.phase == .listening { return .listen }
        if working { return .work }
        if model.review, !model.drafts.isEmpty { return .act }
        if model.typing { return .type }
        return model.resting ? .rest : .idle
    }

    /// The tasks are up, under a smaller sky.
    private var lifted: Bool { model.review && !model.drafts.isEmpty && !model.typing }
    private var skyMode: SkyMode {
        if model.resting { return .off }
        if model.phase == .listening { return .voice }
        if working { return .think }
        // (it flares as new tasks come in, not when the same ones come back up)
        return lifted && !model.fresh.isEmpty ? .found : .rest
    }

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
                    if !(model.review && !model.drafts.isEmpty) {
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
                if model.review, !model.drafts.isEmpty {
                    rows
                        .padding(.top, model.typing ? top : top + side * 0.62)
                        .padding(.bottom, foot + 68)
                }
                footer
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, foot)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) { typeInstead }
            .onChange(of: geo.size.width, initial: true) { _, width in narrow = width < 400 }
        }
        .task(id: working) {
            waited = false
            guard working else { return }
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { waited = true }
        }
        .accessibilityAction(.escape) { model.back() }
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
            } else if (!model.said.isEmpty || !model.saying.isEmpty) && (!model.review || lifted) {
                SpokenWords(said: model.said, saying: model.saying)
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

    /// The tasks, right under the sky (or where the typing was): each can be reworded, moved, or left out.
    private var rows: some View {
        let items = model.drafts.items
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(items) { draft in
                        DraftRow(model: model, draft: draft, today: today, last: true, field: $field,
                                 editing: field?.draft == draft.id, noting: field == .note(draft.id))
                            .background {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.surface)
                                    .onTapGesture { if field != nil { field = nil } }
                            }
                            .overlay {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(Color.line, lineWidth: 1)
                                    .allowsHitTesting(false)
                            }
                            .id(draft.id)
                            .modifier(ComingIn(order: model.fresh[draft.id]) { model.fresh[draft.id] = nil })
                            .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    }
                    if let problem = model.problem, !model.busy {
                        line(problem.message, color: .ink2, font: Tokens.Typography.body)
                    } else if model.out, !model.busy, model.count > 0 {
                        // Why there's no speaking more: said once, quietly, under the tasks.
                        line(VoiceCopy.limit, color: .ink3, font: Tokens.Typography.footnote)
                    }
                }
                .frame(maxWidth: 584)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity)
                .animation(reduceMotion ? Motion.reduced : Motion.out(), value: items.map(\.id))
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            // The new tasks in sight (the ones from before scroll up out of the way).
            .onChange(of: model.fresh.isEmpty) { _, settled in
                guard !settled, let last = items.last?.id else { return }
                withAnimation(reduceMotion ? nil : Motion.out()) { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tasks to add")
    }

    private func line(_ text: String, color: Color, font: TypeStep) -> some View {
        Text(text)
            .font(.token(font))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8)
            .padding(.top, 10)
    }

    // MARK: The foot

    /// Type instead (or Speak instead), at the top right. Typing is sorted by the AI too: with today's tokens used up
    /// there's nothing to switch to.
    @ViewBuilder
    private var typeInstead: some View {
        if model.hears, !(model.out && !model.typing) {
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
        case .act: !model.fresh.isEmpty && !model.typing ? 1.1 : 0.2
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
        case .ask:
            Text(n == 1 ? "Leave without adding this task?" : "Leave without adding these \(n) tasks?")
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(Color.ink)
                .padding(.trailing, 6)
            VoiceButton("Keep", variant: .secondary, wide: regular) { model.confirming = false }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("speak.keep")
            VoiceButton("Leave", variant: .dangerQuiet, wide: regular, action: model.close)
                .accessibilityIdentifier("speak.leave")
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
        case .act:
            cancel
            if model.problem?.again != nil {
                VoiceButton("Try again", variant: .secondary, wide: regular, action: model.retry)
                    .accessibilityIdentifier("speak.retry")
            } else {
                VoiceButton(variant: .secondary, wide: regular, action: model.more) {
                    HStack(spacing: 8) {
                        if !model.typing, !narrow { SkyMark() }
                        Text(model.typing ? "Type more" : n > 0 ? "Speak more" : "Speak again")
                    }
                    .fixedSize()
                }
                .disabled(model.out)
                .wakesSkyMark()
                .accessibilityIdentifier("speak.more")
            }
            VoiceButton(variant: .primary, wide: regular, action: add) {
                HStack(spacing: 8) {
                    Text(n > 0 ? "Add \(VoiceCopy.tasks(n))" : "Add tasks")
                    if n > 0, keyHints { KeyHint(key: "↵", tone: .onPrimary) }
                }
                .fixedSize()
            }
            .disabled(n == 0)
            .keyboardShortcut(.return, modifiers: [])
            .accessibilityIdentifier("speak.add")
        case .type:
            cancel
            review(primary: false)
            VoiceButton("Sort into tasks", variant: .primary, wide: regular) { Task { await model.sort(model.text) } }
                .disabled(model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityIdentifier("speak.sort")
        case .rest:
            // Speaking is over for today: a task written by hand is the way on (the tasks already sorted come first).
            cancel
            if n > 0 {
                review(primary: true)
            } else {
                VoiceButton(variant: .primary, wide: regular, action: newTask) {
                    HStack(spacing: 8) {
                        Image(systemName: Icon.plus).font(.system(size: 13, weight: .medium))
                        Text("New task")
                    }
                }
                .accessibilityIdentifier("speak.newTask")
            }
        case .idle:
            cancel
            review(primary: false)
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

    /// One step back: listening, writing down or finding the tasks stops; at the tasks, it asks before leaving.
    private var cancel: some View {
        VoiceButton(variant: .secondary, wide: regular, action: model.back) {
            if narrow {
                Image(systemName: Icon.close).font(.system(size: 15, weight: .semibold))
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

    @ViewBuilder
    private func review(primary: Bool) -> some View {
        let n = model.count
        if n > 0 {
            VoiceButton("Review \(VoiceCopy.tasks(n))", variant: primary ? .primary : .secondary, wide: regular) { model.review = true }
                .accessibilityIdentifier("speak.review")
        }
    }
}

/// What is said, under the sky (SpokenWords.tsx): the words the device is sure of in ink, the ones it isn't yet in gray,
/// centered; the newest four lines show, what was said before them fading out at the top.
private struct SpokenWords: View {
    let said: String
    let saying: String

    @ScaledMetric(relativeTo: .title2) private var lineHeight: CGFloat = 32
    /// More was said than shows: the top line fades.
    @State private var deep = false

    var body: some View {
        let gap = said.isEmpty || saying.isEmpty ? "" : " "
        let room = 4 * lineHeight
        (Text(said).foregroundStyle(Color.ink) + Text(gap + saying).foregroundStyle(Color.ink3))
            .font(.title2)
            .tracking(-0.2)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: Bool.self) { $0.size.height > room + 1 } action: { deep = $0 }
            .frame(maxWidth: .infinity, maxHeight: room, alignment: .bottom)
            .clipped()
            .mask {
                LinearGradient(stops: [.init(color: deep ? .clear : .black, location: 0), .init(color: .black, location: 0.3)],
                               startPoint: .top, endPoint: .bottom)
            }
            .animation(.easeOut(duration: Tokens.Motion.base), value: said)
    }
}

/// Comes in softly a moment after it appears (with Reduce Motion, at once).
private struct FadeIn: ViewModifier {
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.5).delay(delay)) { shown = true } }
    }
}
