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

    private var writing: Bool { focus.wrappedValue == .newTitle }
    private var hasWords: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Group {
            if #available(iOS 26.0, *), !reduceTransparency {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        if !writing { focusButton }
                        field.glassEffect(.regular.interactive(), in: .capsule)
                        trailing
                    }
                }
            } else {
                HStack(spacing: 10) {
                    if !writing { focusButton }
                    field.background {
                        if reduceTransparency {
                            Capsule().fill(.surface).strokeBorder(.line2, lineWidth: 1)
                        } else {
                            Capsule().fill(.bar)
                        }
                    }
                    trailing
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        // What scrolls under the bar fades into the page before it reaches the field, and never shows below it.
        .background {
            LinearGradient(stops: [.init(color: Color.surface.opacity(0), location: 0), .init(color: .surface, location: 0.55)],
                           startPoint: .top, endPoint: .bottom)
                .padding(.top, -12)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
        }
        .animation(Motion.choose(.snappy(duration: Tokens.Motion.fast), reduceMotion: reduceMotion), value: hasWords)
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: writing)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.7), trigger: added)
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
            TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(.ink3))
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(.ink)
                .focused(focus, equals: .newTitle)
                .submitLabel(.return)
                .onSubmit(submit)
                .onChange(of: text) { _, next in
                    if next.count > TaskItem.titleMax { text = String(next.prefix(TaskItem.titleMax)) }
                }
                .onKeyPress(.escape) {
                    text = ""
                    focus.wrappedValue = nil
                    return .handled
                }
                .accessibilityLabel("New task")
                .accessibilityHint("Return adds the task and keeps the field for the next one")
                .accessibilityIdentifier("composer.title")
        }
        .padding(.leading, 16)
        .padding(.trailing, 18)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .contentShape(Capsule())
        // The whole capsule takes the tap, not just the line of text.
        .onTapGesture { focus.wrappedValue = .newTitle }
    }

    /// Return: adds and keeps the keyboard for the next task; on an empty field it puts the keyboard away.
    private func submit() {
        guard hasWords else {
            text = ""
            focus.wrappedValue = nil
            return
        }
        add()
        added += 1
        focus.wrappedValue = .newTitle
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
                guard hasWords else { return focus.wrappedValue = .newTitle }
                add()
                added += 1
                // Adding with the arrow keeps the keyboard, as Return does.
                if writing { focus.wrappedValue = .newTitle }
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
                .simultaneousGesture(TapGesture().onEnded { focus.wrappedValue = nil })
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
    /// A bar of the page's own at the bottom, over the end of what scrolls. On iOS 26 and later it is a real bar to the
    /// system: what scrolls under it softens (the scroll edge effect), so glass controls stay readable. Before, an inset.
    @ViewBuilder
    func bottomBar<Bar: View>(@ViewBuilder _ bar: () -> Bar) -> some View {
        if #available(iOS 26.0, *) {
            safeAreaBar(edge: .bottom, spacing: 0, content: bar)
        } else {
            safeAreaInset(edge: .bottom, spacing: 0, content: bar)
        }
    }
}
