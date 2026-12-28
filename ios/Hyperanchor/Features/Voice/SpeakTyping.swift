import SwiftUI

/// Speak's box for typing (or pasting) everything at once, its buttons right under it: the keyboard has the foot of the
/// screen.
struct SpeakTyping: View {
    let screen: SpeakScreen
    /// Where it begins, under the button in the corner, and how much of the window is in sight over the keyboard.
    let top: CGFloat
    let height: CGFloat

    @Environment(SpeakModel.self) private var speak
    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var focused: Bool
    /// How much room the words over the box take, and the buttons.
    @State private var words: CGFloat = 0
    @State private var buttons = SpeakRoom.button
    @ScaledMetric(relativeTo: .callout) private var line: CGFloat = 21

    private static let edge: CGFloat = 14
    private static let apart: CGFloat = 20
    private static let foot: CGFloat = 16

    /// The box grows with what is written as long as the buttons stay in sight, to eight lines at most; then it scrolls.
    private var lines: ClosedRange<Int> {
        let room = height - top - words - Self.edge * 2 - Self.apart - buttons - Self.foot
        let most = max(2, Int(min(8, room / line)))
        return min(typeSize.isAccessibilitySize ? 2 : 4, most)...most
    }

    var body: some View {
        @Bindable var speak = speak
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    // (the largest text leaves room for the box alone; it says itself what it is for)
                    if !typeSize.isAccessibilitySize {
                        Text(tr("Type your tasks"))
                            .font(.token(Tokens.Typography.title2, weight: .semibold))
                            .tracking(-0.4)
                            .foregroundStyle(.ink)
                            .padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                    }
                    if let hint {
                        Text(hint)
                            .font(.token(Tokens.Typography.body))
                            .foregroundStyle(.ink2)
                            .padding(.bottom, 16)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { words = $0 }
                TextField(tr("Tomorrow morning call the bank. On Friday book the dentist…"), text: $speak.typed, axis: .vertical)
                    .font(.token(Tokens.Typography.callout))
                    .lineLimit(lines)
                    .focused($focused)
                    .padding(Self.edge)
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
                    .accessibilityLabel(tr("What you need to do"))
                    .accessibilityIdentifier("speak.field")
                    .onChange(of: speak.typed) { _, words in
                        if words.count > SpeakScreen.textMax { speak.typed = String(words.prefix(SpeakScreen.textMax)) }
                    }
                SpeakButtons {
                    SpeakStep(tr("Cancel"), key: "Esc", identifier: "speak.cancel", action: speak.cancel)
                        .keyboardShortcut(.cancelAction)
                    SpeakStep(screen.written || speak.count == 0 ? tr("Sort into tasks") : tr("Done|speaking"), key: "⌘↵", primary: true, identifier: "speak.sort", action: screen.send)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!screen.written && speak.count == 0)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { buttons = $0 }
                .frame(maxWidth: .infinity)
                .padding(.top, Self.apart)
                SpeakLine(text: screen.inList)
                    .padding(.top, 16)
            }
            .frame(maxWidth: 600)
            .padding(.horizontal, 24)
            .padding(.bottom, Self.foot)
            .frame(maxWidth: .infinity)
        }
        .contentMargins(.top, top, for: .scrollContent)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .frame(height: height)
        // (after Done the keyboard goes with the words; it is back when they have to be said another way)
        .onChange(of: speak.stage == .sky, initial: true) { _, there in focused = there }
    }

    /// Why nothing came of the words, or how to write them.
    private var hint: String? {
        screen.message ?? (typeSize.isAccessibilitySize ? nil : screen.hears
            ? tr("In any order, as it comes. Each thing to do becomes a task on its day.")
            : tr("Listening isn’t available here, so type or paste. Each thing to do becomes a task on its day."))
    }
}
