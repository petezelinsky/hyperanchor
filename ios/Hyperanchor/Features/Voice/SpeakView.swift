import SwiftUI
import UIKit

/// Speak your tasks: the whole screen, plain (white, or near-black in dark mode). The starry sky listens, the voice
/// spreading over its stars as clouds of light, and the words show under it as they are said; while what was said is
/// written down and sorted, clouds drift through it; then the stars flare and the tasks found are tasks, at once, with
/// nothing to look over or approve. On any screen 500 points tall, iPhones too, the sky steps up and the tasks come in
/// right under it as the cards they now are (SpeakDesk.swift); on an iPhone on its side (or a shorter window) the
/// screen only says how many were added. A moment later it closes by itself, the tasks come into their lists, and one
/// Undo takes them back. Listening ends with Done, after a long silence, or at a minute (counted down over its last
/// seconds). Typing (or pasting) works the same way. With today's AI tokens used up the sky dims, the screen says when
/// speaking is back, and New task writes one by hand. The screen makes no sounds of its own; the start and end of
/// listening, and the tasks landing, are felt.
struct SpeakView: View {
    var body: some View {
        OldSpeakScreen()
            .readsHardwareKeyboard()
    }
}

private struct OldSpeakScreen: View {
    @Environment(AppModel.self) private var app
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @Environment(Toaster.self) private var toaster
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.showsKeyHints) private var keyHints
    @Environment(\.openURL) private var openURL

    @State private var model = OldSpeakModel()
    /// What was added, to say once the screen is gone (with its Undo).
    @State private var notice: TaskStore.Notice?
    @State private var started = 0
    @State private var stopped = 0
    @FocusState private var typingFocused: Bool

    private var wide: Bool { sizeClass == .regular }

    var body: some View {
        GeometryReader { root in
            let desk = SpeakLayout.holdsSky(height: root.size.height + root.safeAreaInsets.top + root.safeAreaInsets.bottom)
            Group {
                if desk {
                    SpeakDesk(model: model, today: clock.today, typingBox: AnyView(typingBox), newTask: writeInstead)
                } else {
                    phone(root)
                }
            }
            .onChange(of: desk, initial: true) { _, desk in model.desk = desk }
        }
        .background(Color.surface.ignoresSafeArea())
        .task { model.open(context) }
        .onDisappear { model.end() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.backgrounded() }
        }
        .onChange(of: model.phase) { old, new in
            if new == .listening { started += 1 } else if old == .listening { stopped += 1 }
        }
        .sensoryFeedback(.start, trigger: started)
        .sensoryFeedback(.stop, trigger: stopped)
        .onChange(of: model.status) { _, status in
            if !status.isEmpty { AccessibilityNotification.Announcement(status).post() }
        }
        .onChange(of: model.typeFocus) {
            // The box appears with the change that asks for it: it takes the keyboard on the next turn.
            DispatchQueue.main.async { typingFocused = true }
        }
        .onChange(of: model.tasksUp) { _, up in
            // The tasks are added: the keyboard goes down.
            if up { typingFocused = false }
        }
    }

    /// An iPhone on its side (or a window too short for the desk): the sky in the middle, the words under it.
    private func phone(_ root: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            header
            stage
            foot(bottomInset: root.safeAreaInsets.bottom)
        }
        // The tasks are added: a tap anywhere closes the screen at once.
        .contentShape(Rectangle())
        .onTapGesture { if model.tasksUp { model.close() } }
    }

    private var context: OldSpeakModel.Context {
        OldSpeakModel.Context(
            backend: app.session.backend,
            today: { [clock] in clock.today },
            weekStart: { [prefs] in prefs.weekStart },
            language: prefs.voiceLanguage,
            sample: store.tasks.values.sorted { $0.updatedAt > $1.updatedAt }.prefix(40).map(\.title),
            simulated: app.launch.uiTest,
            onDevice: ProcessInfo.processInfo.arguments.contains("-listenOnDevice"),
            unauthorized: { [store] in store.onUnauthorized?() },
            add: added,
            close: close
        )
    }

    /// What was found becomes tasks, in the order it was said, the moment it is found.
    private func added(_ tasks: [TaskDraft]) {
        notice = store.addDrafts(tasks, today: clock.today)
        Haptics.success()
    }

    /// The screen goes; what was added is said on the page under it, where one Undo takes all of it back.
    private func close() {
        if let notice {
            if let step = notice.undo {
                toaster.show(notice.message, action: "Undo") { [store] in _ = store.undo(step) }
            } else {
                toaster.show(notice.message)
            }
        }
        notice = nil
        dismiss()
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            // Leaves: listening, writing down or sorting stops, and nothing is added.
            VoiceButton(variant: .secondary, size: .md, action: model.close) {
                HStack(spacing: 8) {
                    Image(systemName: Icon.close).font(.icon(12))
                    Text("Cancel")
                    if keyHints { KeyHint(key: "Esc", tone: .onSecondary) }
                }
            }
            .tapTarget()
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("speak.cancel")
            Spacer(minLength: 8)
            // Typing is sorted by the AI too: with today's tokens used up there's nothing to switch to (and once the
            // tasks are added, nothing left to do).
            if model.hears, !(model.out && !model.typing), !model.tasksUp {
                VoiceButton(model.typing ? "Speak instead" : "Type instead", variant: .plain, size: .md) { model.type(!model.typing) }
                    .tapTarget()
                    .disabled(model.busy || model.hearing)
                    .accessibilityIdentifier("speak.type")
            }
        }
        .padding(.horizontal, wide ? 16 : 12)
        .frame(minHeight: wide ? 56 : 52)
    }

    // MARK: The stage

    /// The sky and the words, or a box to type into, in the middle of the room it has.
    private var stage: some View {
        GeometryReader { geo in
            ScrollView {
                Group {
                    if model.typing { typingBox } else { voice(room: geo.size.height) }
                }
                .padding(.horizontal, wide ? 24 : 16)
                .padding(.top, 8)
                .padding(.bottom, wide ? 24 : 16)
                .frame(maxWidth: .infinity, minHeight: geo.size.height)
                // A tap on the page beside the box puts the keyboard away (what's typed stays).
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { if typingFocused { typingFocused = false } }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
    }

    /// The sky, as big as the room allows (320 points at most, leaving 150 under it for what's happening and what was
    /// said: the web's `min(320px, 60cqh, 100cqh - 150px)`), and those words under it. Today's tokens used up, it
    /// rests, dim and still, until they start over.
    private func voice(room: CGFloat) -> some View {
        let diameter = max(0, min(320, room * 0.6, room - 150))
        return VStack(spacing: 0) {
            SkyView(engine: model.sky, mode: model.skyMode)
                .frame(width: diameter, height: diameter)
                .accessibilityHidden(true)
            Caption(model: model)
                .padding(.top, 4)
            words
                .padding(.top, 8)
        }
    }

    /// What was heard (quieter while it is sorted), or what went wrong, or what to say: a quiet line, and an example
    /// under it, smaller still (or, with today's tokens used up, when speaking is back); once the tasks are added, how
    /// many.
    private var words: some View {
        Group {
            if model.tasksUp {
                AddedNote(count: model.count)
                    .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.base)))
            } else if model.resting {
                VStack(spacing: 6) {
                    Text(VoiceCopy.usedUp)
                        .font(.token(wide ? Tokens.Typography.headline : Tokens.Typography.callout))
                        .foregroundStyle(Color.ink)
                    Text(VoiceCopy.untilThen)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(Color.ink3)
                }
                .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.base)))
            } else if let problem = model.problem, model.phase != .listening {
                Text(problem.message)
                    .font(.token(wide ? Tokens.Typography.headline : Tokens.Typography.callout))
                    .foregroundStyle(Color.ink2)
            } else if !model.said.isEmpty || !model.saying.isEmpty {
                (Text(model.said).foregroundStyle(model.busy ? Color.ink3 : .ink)
                    + Text(model.saying.isEmpty ? "" : (model.said.isEmpty ? "" : " ") + model.saying).foregroundStyle(Color.ink3))
                    .font(wide ? .title3.weight(.medium) : .token(Tokens.Typography.headline, weight: .medium))
                    .animation(.easeOut(duration: Tokens.Motion.base), value: model.busy)
            } else if let hint = model.hint {
                VStack(spacing: 6) {
                    Text(hint.line)
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(Color.ink2)
                    if let example = hint.example {
                        Text(example)
                            .font(.token(Tokens.Typography.footnote))
                            .foregroundStyle(Color.ink3)
                    }
                }
                .id(hint.line)
                .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.base)))
            }
        }
        .multilineTextAlignment(.center)
        .lineLimit(typeSize.isAccessibilitySize ? 8 : 4)
        .frame(maxWidth: 560)
        .frame(minHeight: wide ? 60 : 52, alignment: .top)
        .accessibilityIdentifier("speak.words")
    }

    private var typingBox: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 0) {
            Text("Type your tasks")
                .font(.token(Tokens.Typography.title2, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            Text(model.hears
                 ? "In any order, as it comes. Each thing to do becomes a task on its day."
                 : "Listening isn’t available here, so type or paste. Each thing to do becomes a task on its day.")
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(Color.ink2)
                .padding(.top, 4)
            TextField("Tomorrow morning call the bank. On Friday book the dentist…", text: $model.text, axis: .vertical)
                .font(.callout)
                .lineLimit(4...12)
                .padding(14)
                // The whole box takes the tap, its edges too, not just the lines of text.
                .background {
                    RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
                        .fill(Color.surface2)
                        .onTapGesture { typingFocused = true }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
                        .strokeBorder(typingFocused ? Color.line2 : .line, lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .focused($typingFocused)
                .disabled(model.busy || model.tasksUp)
                .padding(.top, 16)
                .accessibilityLabel("What you need to do")
                .accessibilityIdentifier("speak.field")
                .onChange(of: model.text) { _, text in
                    if text.count > OldSpeakModel.textMax { model.text = String(text.prefix(OldSpeakModel.textMax)) }
                }
            // (the screen is short here: what was added is said under the box)
            if model.tasksUp, !model.desk {
                AddedNote(count: model.count)
                    .padding(.top, 16)
                    .transition(.opacity.animation(.easeOut(duration: Tokens.Motion.base)))
            }
        }
        .frame(maxWidth: 600, alignment: .leading)
        .padding(.top, 16)
    }

    // MARK: The foot

    /// The next step, in the middle, on the same white (none once the tasks are added).
    private func foot(bottomInset: CGFloat) -> some View {
        // The web keeps the buttons a phone's home bar (or 16 points) off the bottom, 36 on iPad; with the keyboard up,
        // just clear of it.
        let bottom: CGFloat = bottomInset > 100 ? 8 : max(wide ? 16 : 0, (wide ? 36 : 16) - bottomInset)
        return HStack(spacing: 8) {
            if model.tasksUp {
                Color.clear.frame(height: 44)
            } else if model.resting {
                // Speaking is over for today: a task written by hand is the way on.
                VoiceButton(variant: .primary, fill: !wide, wide: wide, action: writeInstead) {
                    HStack(spacing: 8) {
                        Image(systemName: Icon.plus).font(.icon(13))
                        Text("New task")
                    }
                }
                .accessibilityIdentifier("speak.newTask")
            } else if model.typing {
                VoiceButton("Sort into tasks", variant: .primary, fill: !wide, wide: wide) { Task { await model.sort(model.text) } }
                    .disabled(model.busy || model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityIdentifier("speak.sort")
            } else if let problem = model.problem, problem.settings, model.phase == .idle {
                VoiceButton("Open Settings", variant: .primary, fill: !wide, wide: wide) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .accessibilityIdentifier("speak.settings")
            } else if model.problem?.audio != nil, model.phase == .idle {
                VoiceButton(variant: .secondary, fill: !wide, wide: wide, action: model.listen) { speakAgain }
                    .wakesSkyMark()
                VoiceButton("Try again", variant: .primary, fill: !wide, wide: wide, action: model.retry)
                    .accessibilityIdentifier("speak.retry")
            } else if model.phase == .listening {
                VoiceButton(variant: .primary, fill: !wide, wide: wide, action: model.stop) {
                    HStack(spacing: 8) {
                        Text("Done")
                        if keyHints { KeyHint(key: "↵", tone: .onPrimary) }
                    }
                }
                .keyboardShortcut(.return, modifiers: [])
                .accessibilityLabel("Done speaking")
                .accessibilityIdentifier("speak.done")
            } else {
                VoiceButton(variant: .primary, fill: !wide, wide: wide, action: model.listen) { speakAgain }
                    .disabled(model.busy || model.hearing || model.out || model.starting)
                    .wakesSkyMark()
                    .accessibilityIdentifier("speak.again")
            }
        }
        .padding(.horizontal, wide ? 24 : 16)
        .padding(.top, wide ? 12 : 8)
        .padding(.bottom, bottom)
        .frame(maxWidth: .infinity)
    }

    private var speakAgain: some View {
        SkyLabel(text: "Speak again")
    }

    // MARK: Adding

    /// Today's tokens are used up: the screen gives way to a task written by hand (as N would open it), once it's down.
    private func writeInstead() {
        model.close()
        Task { [router] in
            try? await Task.sleep(for: .milliseconds(350))
            router.newTask()
        }
    }
}

/// "Listening · 0:12", "Writing it down…", "Sorting into tasks…": its own view, so the clock ticking redraws only it.
private struct Caption: View {
    let model: OldSpeakModel

    var body: some View {
        Text(model.caption)
            .font(.token(Tokens.Typography.caption))
            .monospacedDigit()
            .foregroundStyle(Color.ink3)
            .frame(minHeight: 18)
    }
}
