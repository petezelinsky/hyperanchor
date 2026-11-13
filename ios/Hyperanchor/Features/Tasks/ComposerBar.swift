import SwiftUI

/// iPhone: what there is to do, at the bottom of the screen where the thumb is — Focus, the field new tasks are written
/// in, and Speak. The field works like the message field people already know: write, then Return or the arrow adds the
/// task and the field stays for the next one. Before anything is typed, the round button after it is Speak; with words
/// in the field it becomes the arrow that adds them. While writing, the bar rides on top of the keyboard and Focus
/// steps aside. The keyboard goes away the usual ways: drag the list down, tap anywhere outside, or Return on an empty
/// field. (Liquid Glass on iOS 26 and later; a material before, and solid with Reduce Transparency. iPad keeps the
/// web's "New task" row at the top of the list and Focus in the bar on top.)
struct ComposerBar: View {
    @Binding var text: String
    var focus: FocusState<TaskField?>.Binding
    var placeholder = "New task"
    /// The server offers speaking tasks: Speak shows while the field is empty.
    let speaks: Bool
    /// Adds what's written (the caller clears `text`).
    let add: () -> Void

    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The field and the round button are one height, growing with the text size.
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 50
    /// Counts the tasks added from here: each one is felt under the finger.
    @State private var added = 0
    /// The field has the keyboard. Kept here, beside the field, and passed on to the page's own focus (`focus`), which
    /// the page also uses to ask for the keyboard (N, a "+", the welcome note).
    @FocusState private var fieldFocused: Bool

    private var writing: Bool { fieldFocused }
    private var hasWords: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Group {
            if #available(iOS 26.0, *), !reduceTransparency {
                GlassEffectContainer(spacing: 10) {
                    // The round buttons stay level with the field's last line when a long title wraps.
                    HStack(alignment: .bottom, spacing: 10) {
                        if !writing { focusButton }
                        field.glassEffect(.regular.interactive(), in: shape)
                        trailing
                    }
                }
            } else {
                HStack(alignment: .bottom, spacing: 10) {
                    if !writing { focusButton }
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
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        // What scrolls toward the bar fades into the page before it reaches the field, and never shows behind or below it.
        .background {
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.surface.opacity(0), .surface], startPoint: .top, endPoint: .bottom)
                    .frame(height: 32)
                Color.surface
            }
            .padding(.top, -24)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
        .animation(Motion.choose(.snappy(duration: Tokens.Motion.fast), reduceMotion: reduceMotion), value: hasWords)
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: writing)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: added)
        // Like the system's bars it grows with the text only so far (the round buttons would crowd the field out).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onChange(of: fieldFocused) { _, has in
            if has {
                if focus.wrappedValue != .newTitle { focus.wrappedValue = .newTitle }
            } else if focus.wrappedValue == .newTitle {
                focus.wrappedValue = nil
            }
        }
        // Toasts float just above the bar, not over it.
        .toastInset(height + 16 + 8)
    }

    // MARK: The field

    private var field: some View {
        HStack(spacing: 12) {
            // "+" at rest; once writing, the empty box of the task about to be.
            ZStack {
                Image(systemName: Icon.plus)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(.ink2)
                    .opacity(writing ? 0 : 1)
                    .scaleEffect(writing ? 0.6 : 1)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(.checkRing, lineWidth: 1.5)
                    .frame(width: 20, height: 20)
                    .opacity(writing ? 1 : 0)
                    .scaleEffect(writing ? 1 : 0.6)
            }
            .frame(width: 20, height: 20)
            .accessibilityHidden(true)
            // A field that grows with a long title. Such a field takes Return as a line break instead of giving the
            // keyboard up, which is what keeps the keyboard in place from one task to the next (a one-line field lets
            // go of it for a moment on every Return, and the list then can't tell where its visible end is).
            TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(.ink3), axis: .vertical)
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(.ink)
                .lineLimit(1...4)
                .focused(focus, equals: .newTitle)
                .focused($fieldFocused)
                .submitLabel(.return)
                .onChange(of: text) { _, next in typed(next) }
                .onKeyPress(.escape) {
                    text = ""
                    fieldFocused = false
                    return .handled
                }
                .accessibilityLabel("New task")
                .accessibilityHint("Return adds the task and keeps the field for the next one")
                .accessibilityIdentifier("composer.title")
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

    /// What the keyboard just did to the text. A line break at the end is Return: the task is added (or, with nothing
    /// written, the keyboard put away). Line breaks elsewhere come from pasting and become spaces: a title is one line.
    private func typed(_ next: String) {
        guard next.contains(where: \.isNewline) else {
            if next.count > TaskItem.titleMax { text = String(next.prefix(TaskItem.titleMax)) }
            return
        }
        let returned = next.last?.isNewline == true
        let line = next.split(whereSeparator: \.isNewline).joined(separator: " ")
        text = String(line.prefix(TaskItem.titleMax))
        if returned { submit() }
    }

    /// Return: adds and keeps the keyboard for the next task; on an empty field it puts the keyboard away.
    private func submit() {
        guard hasWords else {
            text = ""
            fieldFocused = false
            return
        }
        add()
        added += 1
        fieldFocused = true
    }

    // MARK: Focus

    /// Focus: one task at a time, on the day picked. Dimmed when that day has nothing left to do.
    private var focusButton: some View {
        let hasOpen = store.tasks(on: router.selected).contains { !$0.done }
        return Button {
            router.startFocus(hasOpen: hasOpen)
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
        .accessibilityIdentifier("focus")
        .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
    }

    // MARK: The round button: Speak, or the arrow that adds

    @ViewBuilder
    private var trailing: some View {
        if hasWords || !speaks {
            Button {
                guard hasWords else { return fieldFocused = true }
                add()
                added += 1
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: (height * 0.36).rounded(), weight: .semibold))
                    .foregroundStyle(hasWords ? Color.onPrimary : .ink3)
                    .frame(width: height, height: height)
                    .background(hasWords ? Color.primaryFill : .surface3, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel("Add task")
            .accessibilityIdentifier("composer.add")
            .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
        } else {
            SpeakButton(.compact, size: height)
                // Speaking takes over from the keyboard.
                .simultaneousGesture(TapGesture().onEnded { fieldFocused = false })
                .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
        }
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
    func bottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        safeAreaInset(edge: .bottom, spacing: 0, content: bar)
    }
}
