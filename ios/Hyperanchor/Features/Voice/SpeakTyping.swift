import SwiftUI

/// Speak's box for typing (or pasting) everything at once, its buttons right under it: the keyboard has the foot of the
/// screen.
struct SpeakTyping: View {
    let screen: SpeakScreen
    let room: SpeakRoom

    @Environment(SpeakModel.self) private var speak
    @FocusState private var focused: Bool

    var body: some View {
        @Bindable var speak = speak
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Type your tasks")
                    .font(.token(Tokens.Typography.title2, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(hint)
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(.ink2)
                    .padding(.top, 4)
                TextField("Tomorrow morning call the bank. On Friday book the dentist…", text: $speak.typed, axis: .vertical)
                    .font(.token(Tokens.Typography.callout))
                    .lineLimit(4...8)
                    .focused($focused)
                    .padding(14)
                    // The whole box takes the tap, its edges too, not just the lines of text.
                    .background {
                        RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
                            .fill(.surface2)
                            .onTapGesture { focused = true }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
                            .strokeBorder(focused ? .line2 : .line, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .padding(.top, 16)
                    .accessibilityLabel("What you need to do")
                    .accessibilityIdentifier("speak.field")
                    .onChange(of: speak.typed) { _, words in
                        if words.count > SpeakScreen.textMax { speak.typed = String(words.prefix(SpeakScreen.textMax)) }
                    }
                SpeakButtons {
                    SpeakStep("Cancel", key: "Esc", identifier: "speak.cancel", action: speak.cancel)
                        .keyboardShortcut(.cancelAction)
                    SpeakStep(screen.written || speak.count == 0 ? "Sort into tasks" : "Done", key: "⌘↵", primary: true, identifier: "speak.sort", action: screen.send)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!screen.written && speak.count == 0)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 20)
                SpeakLine(text: screen.inList)
                    .padding(.top, 16)
            }
            .frame(maxWidth: 600)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
        .contentMargins(.top, room.typingTop, for: .scrollContent)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        // (after Done the keyboard goes with the words; it is back when they have to be said another way)
        .onChange(of: speak.stage == .sky, initial: true) { _, there in focused = there }
    }

    /// Why nothing came of the words, or how to write them.
    private var hint: String {
        screen.message ?? (screen.hears
            ? "In any order, as it comes. Each thing to do becomes a task on its day."
            : "Listening isn’t available here, so type or paste. Each thing to do becomes a task on its day.")
    }
}
