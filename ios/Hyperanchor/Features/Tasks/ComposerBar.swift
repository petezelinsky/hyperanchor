import SwiftUI

/// iPhone: what there is to do, at the bottom of the screen where the thumb is — Focus, the field new tasks are written
/// in, and Speak. The field works like the message field people already know: write, then Return or the arrow adds the
/// task and the field stays for the next one. Before anything is typed, the round button after it is Speak; with words
/// in the field it becomes the arrow that adds them. While writing, the bar rides on top of the keyboard and Focus
/// steps aside. The keyboard goes away the usual ways: drag the list down, tap anywhere outside, or Return on an empty
/// field. What's written and not yet added stays in the field from page to page (`Router.draft`). As the words rest,
/// Claude's guess of the task's size shows at the field's end as a small tag, a tap away from the six sizes; the task
/// gets the size shown (the person's pick wins). (Liquid Glass on
/// iOS 26 and later; a material before, and solid with Reduce Transparency. iPad keeps the web's "New task" row at the
/// top of the list and Focus in the bar on top.)
struct ComposerBar: View {
    var focus: FocusState<TaskField?>.Binding
    var placeholder = "New task"
    /// What VoiceOver calls the field: where the page shows several days, it says which one the task goes to.
    var spoken = "New task"
    /// The server offers speaking tasks: Speak shows while the field is empty.
    let speaks: Bool
    /// Adds a task with these words (trimmed, never empty) and the size it takes: the person's pick, or Claude's guess
    /// for its very words (none: it's sized in the background).
    /// Said inside the bar's own animation: whatever the page changes there moves with the row coming in.
    let add: (String, SizeChange?) -> Void

    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @State private var guesser = SizeGuesser.shared
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The field and the round button are one height, growing with the text size.
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 50
    /// The field has the keyboard. Kept here, beside the field, and passed on to the page's own focus (`focus`), which
    /// the page also uses to ask for the keyboard (N, a "+", the welcome note).
    @FocusState private var fieldFocused: Bool

    /// Between the field and the round buttons.
    private let gap: CGFloat = 10

    private var writing: Bool { fieldFocused }
    private var words: String { router.draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var hasWords: Bool { !words.isEmpty }

    var body: some View {
        // The round buttons stay level with the field's last line when a long title wraps.
        HStack(alignment: .bottom, spacing: 0) {
            // (Outside the glass the field and Speak share: a container draws what is in it by itself, and Focus could
            // not fade in there. The gap after it is its own, so it goes with it and the field starts at the page's edge.)
            focusButton
            if #available(iOS 26.0, *), !reduceTransparency {
                GlassEffectContainer(spacing: gap) {
                    HStack(alignment: .bottom, spacing: gap) {
                        field.glassEffect(.regular.interactive(), in: shape)
                        trailing
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: gap) {
                    field.background {
                        if reduceTransparency {
                            shape.fill(.surface).strokeBorder(.line2, lineWidth: 1)
                        } else {
                            shape.fill(.bar)
                        }
                    }
                    trailing
                }
            }
        }
        .overlay(alignment: .bottomTrailing) { adding }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        // What scrolls toward the bar fades into the page before it reaches the field, and never shows behind or below it.
        .background {
            ZStack {
                // The fade starts above the bar, over the end of the list: there the list keeps its taps.
                VStack(spacing: 0) {
                    LinearGradient(colors: [Color.surface.opacity(0), .surface], startPoint: .top, endPoint: .bottom)
                        .frame(height: 32)
                    Color.surface
                }
                .padding(.top, -24)
                .allowsHitTesting(false)
                // Within the bar nothing behind it answers: a tap beside a button never reaches a row it can't see.
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .accessibilityHidden(true)
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: writing)
        // Riding on the keyboard the bar moves as one piece; what changes inside it is measured from the bar.
        .geometryGroup()
        .onChange(of: fieldFocused) { _, has in
            if has {
                if focus.wrappedValue != .newTitle { focus.wrappedValue = .newTitle }
            } else if focus.wrappedValue == .newTitle {
                focus.wrappedValue = nil
            }
        }
        .sizeGuesses()
        .onAppear { guesser.write(router.draft) }
        .onChange(of: router.draft) { _, words in guesser.write(words) }
        // Toasts float just above the bar, not over it.
        .toastInset(height + 16 + 8)
    }

    // MARK: The field

    private var field: some View {
        HStack(spacing: 12) {
            // "+" at rest; once writing, the empty box of the task about to be.
            ZStack {
                Image(systemName: Icon.plus)
                    .font(.icon(15))
                    .foregroundStyle(.ink2)
                    .opacity(writing ? 0 : 1)
                    .scaleEffect(writing ? 0.6 : 1)
                Circle()
                    .strokeBorder(.checkRing, lineWidth: 1.5)
                    .frame(width: 20, height: 20)
                    .opacity(writing ? 1 : 0)
                    .scaleEffect(writing ? 1 : 0.6)
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            ComposerField(text: draft, style: .callout, spoken: spoken,
                          hint: "Return adds the task and keeps the field for the next one", identifier: "composer.title",
                          onReturn: submit, onEscape: letGo)
                .focused(focus, equals: .newTitle)
                .focused($fieldFocused)
                // In its place the moment the field is empty: it never fades or slides in.
                .overlay(alignment: .topLeading) {
                    Text(placeholder)
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(.ink3)
                        .lineLimit(1)
                        .opacity(router.draft.isEmpty ? 1 : 0)
                        .transaction { $0.animation = nil }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            // Claude's guess of its size, once the words rest: the tag alone, a tap away from the six sizes.
            SizeGuessChip(guesser: guesser, look: .compact)
                .padding(.vertical, -10)
                .padding(.leading, -6)
                .padding(.trailing, -12)
        }
        .padding(.leading, 16)
        .padding(.trailing, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .contentShape(shape)
        // The whole field takes the tap, not just the line of text.
        .onTapGesture { fieldFocused = true }
    }

    /// The field's outline: a capsule while it is one line; the same corners once a long title wraps.
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: height / 2, style: .continuous) }

    /// What's written: the router keeps it, so it stays in the field from page to page.
    private var draft: Binding<String> {
        let router = router
        return Binding(get: { router.draft }, set: { router.draft = $0 })
    }

    /// Return — wherever the cursor is — or the arrow: the task is added and the field stays, with the keyboard, for
    /// the next one. One change, one motion: the field empties, the row is there and the list makes room for it in the
    /// same frame. With nothing written, Return puts the keyboard away.
    private func submit() {
        let title = words.cut(to: TaskItem.titleMax)
        guard !title.isEmpty else {
            router.draft = ""
            fieldFocused = false
            return
        }
        let size = guesser.taken
        animated(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion)) {
            add(title, size)
            router.draft = ""
            guesser.clear()
        }
        Haptics.add()
        // The arrow adds with the keyboard away too, and then brings it up for the next one.
        if !fieldFocused { fieldFocused = true }
    }

    /// Esc: what was typed is let go.
    private func letGo() {
        router.draft = ""
        guesser.clear()
        fieldFocused = false
    }

    // MARK: Focus

    /// Focus: one task at a time, on the day picked. Dimmed when that day has nothing left to do. While writing it steps
    /// aside and the field grows over its place, in one move with the keyboard. (It stays in the row, shrunk to nothing:
    /// a glass button taken out of it would be gone in the first frame, long before the field sets off.)
    private var focusButton: some View {
        let hasOpen = store.tasks(on: router.selected).contains { !$0.done }
        return Button {
            router.startFocus(on: router.selected, hasOpen: hasOpen)
        } label: {
            FocusGlyph(size: (height * 0.4).rounded())
                .foregroundStyle(.ink)
                .opacity(hasOpen ? 1 : 0.4)
                .frame(width: height, height: height)
                .contentShape(Circle())
                .modifier(RoundGlass())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(!hasOpen)
        .accessibilityLabel("Focus")
        .accessibilityHint("One task at a time")
        .accessibilityShowsLargeContentViewer { Label("Focus", systemImage: Icon.focus) }
        .accessibilityIdentifier("focus")
        .scaleEffect(writing && !reduceMotion ? 0.6 : 1)
        .opacity(writing ? 0 : 1)
        .frame(width: writing ? 0 : height)
        .padding(.trailing, writing ? 0 : gap)
        .allowsHitTesting(!writing)
        .accessibilityHidden(writing)
    }

    // MARK: The round button: Speak, or the arrow that adds

    /// Speak, in the row with the field. The arrow that adds stands over it (`adding`).
    @ViewBuilder
    private var trailing: some View {
        if speaks {
            SpeakButton(.compact, size: height)
                // Speaking takes over from the keyboard.
                .simultaneousGesture(TapGesture().onEnded { fieldFocused = false })
                .allowsHitTesting(!hasWords)
                .accessibilityHidden(hasWords)
        } else {
            // No Speak to offer: the arrow waits, gray, for the first word.
            arrow(.ink3, on: .surface3)
                .onTapGesture { fieldFocused = true }
                .accessibilityHidden(true)
        }
    }

    /// The arrow's black disc grows over Speak with the first letter and shrinks away again when the field empties: black
    /// all the way, never a gray in between. (Laid over the whole row, as glass is drawn above what shares its container.
    /// Reduce Motion: a short fade.)
    private var adding: some View {
        Button(action: submit) { arrow(.onPrimary, on: .primaryFill) }
            .buttonStyle(PressScaleStyle())
            .scaleEffect(hasWords || reduceMotion ? 1 : 0.01)
            .opacity(hasWords || !reduceMotion ? 1 : 0)
            .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: hasWords)
            .allowsHitTesting(hasWords)
            .accessibilityLabel("Add task")
            .accessibilityShowsLargeContentViewer { Label("Add task", systemImage: "arrow.up") }
            .accessibilityIdentifier("composer.add")
            .accessibilityHidden(!hasWords)
    }

    private func arrow(_ ink: Color, on disc: Color) -> some View {
        Image(systemName: "arrow.up")
            .font(.system(size: (height * 0.36).rounded(), weight: .semibold))
            .foregroundStyle(ink)
            .frame(width: height, height: height)
            .background(disc, in: Circle())
            .contentShape(Circle())
    }
}

/// A round control beside the field: Liquid Glass on iOS 26 and later, a material disc with a hairline before, solid
/// with Reduce Transparency (as the Speak button is).
private struct RoundGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            content.glassEffect(.regular.interactive(), in: .circle)
        } else {
            content
                .background {
                    if reduceTransparency { Circle().fill(Color.surface) } else { Circle().fill(.regularMaterial) }
                }
                .overlay { Circle().strokeBorder(Color.line2, lineWidth: 1) }
        }
    }
}

/// A round control that gives a little under the finger.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

extension View {
    /// A bar of the page's own at the bottom, over the end of what scrolls (the bar fades the page under itself).
    /// A plain inset on purpose: iOS 26's `safeAreaBar` loses track of a text field's focus inside it (26.3).
    /// Like the system's bars it grows with the text only so far: past the largest of the standard sizes its round
    /// buttons would crowd the field out. (Said here, around the bar, so the bar's own measures follow it too.)
    ///
    /// `away`: the bar steps aside, as while a row of the list is written in, and the keyboard comes right under the list.
    /// Only the bar itself is seen going; the room it leaves changes at once. Were that room animated, the list would be
    /// cut short for as long, and the rows lower down would vanish before the keyboard is there to cover them.
    func bottomBar<Bar: View>(away: Bool = false, @ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) {
            if !away {
                bar()
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .transition((UIAccessibility.isReduceMotionEnabled ? AnyTransition.opacity : .move(edge: .bottom).combined(with: .opacity))
                        .animation(TaskActions.motion(Motion.out(Tokens.Motion.fast))))
            }
        }
    }
}
