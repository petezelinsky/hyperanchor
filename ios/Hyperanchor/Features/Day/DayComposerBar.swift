import SwiftUI

/// iPhone: new tasks are written at the bottom, where the thumb is — a glass capsule pinned above the home indicator
/// (and above the keyboard while typing), with Speak beside it. Return adds the task at the end of the day's list and
/// keeps the field open for the next one. The list scrolls under it. (iPad keeps the web's "New task" at the top.)
struct DayComposerBar: View {
    @Binding var text: String
    var focus: FocusState<TaskField?>.Binding
    let speaks: Bool
    /// The new task's size as it is written (Claude's guess, or the pick), at the end of the field.
    var size: ComposerSize?
    var sizing = false
    let add: () -> Void

    @Environment(SizeGuesser.self) private var guesser

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ScaledMetric(relativeTo: .callout) private var height: CGFloat = 50

    var body: some View {
        Group {
            if #available(iOS 26.0, *), !reduceTransparency {
                GlassEffectContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        field.glassEffect(.regular.interactive(), in: .capsule)
                        if speaks { SpeakButton() }
                    }
                }
            } else {
                HStack(spacing: 10) {
                    field
                        .background {
                            if reduceTransparency {
                                Capsule().fill(.surface).strokeBorder(.line2, lineWidth: 1)
                            } else {
                                Capsule().fill(.bar)
                            }
                        }
                    if speaks { SpeakButton() }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        // Toasts float just above the bar, not over it.
        .toastInset(height + 16 + 8)
    }

    private var field: some View {
        HStack(spacing: 10) {
            Image(systemName: Icon.plus)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(.ink2)
                .accessibilityHidden(true)
            // One line, as quick capture is: Return adds (on-screen and hardware keyboards alike, after the keyboard has
            // settled its autocorrection) and the field keeps the keyboard for the next one.
            TextField("New task", text: $text, prompt: Text("New task").foregroundStyle(.ink3))
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(.ink)
                .focused(focus, equals: .newTitle)
                .submitLabel(.return)
                .onSubmit {
                    add()
                    focus.wrappedValue = .newTitle
                }
                .onChange(of: text) { _, next in
                    if next.count > TaskItem.titleMax { text = String(next.prefix(TaskItem.titleMax)) }
                    size?.typed(next, sizing: sizing, guesser: guesser)
                }
                .onKeyPress(.escape) {
                    text = ""
                    focus.wrappedValue = nil
                    return .handled
                }
                .accessibilityLabel("New task title")
                .accessibilityHint("Adds the task at the end of the day")
                .accessibilityIdentifier("composer.title")
            if let size {
                ComposerSizeButton(model: size, sizing: sizing, compact: true)
                    .padding(.vertical, -10)
                    .padding(.trailing, -10)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
        .contentShape(Capsule())
    }
}
