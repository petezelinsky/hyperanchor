import SwiftUI

/// A word to choose among a few in a line, in a flat gray capsule 34 points high, as the menu's own; it answers
/// in 44. The chosen one is a shade darker, and its words are ink.
struct WordCapsule<Sign: View>: View {
    let word: String
    /// How many it holds.
    var count: Int?
    var on = false
    /// Something to do at once, not a choice that stays: drawn as strong as the chosen one, without being it.
    var acts = false
    /// Closer around its words, where a line of them would be too long.
    var tight = false
    let sign: Sign
    let action: () -> Void

    /// From the words to the capsule's ends.
    static var inset: CGFloat { 13 }

    init(word: String, count: Int? = nil, on: Bool = false, acts: Bool = false, tight: Bool = false, @ViewBuilder sign: () -> Sign, action: @escaping () -> Void) {
        self.word = word
        self.count = count
        self.on = on
        self.acts = acts
        self.tight = tight
        self.sign = sign()
        self.action = action
    }

    var body: some View {
        let signed = Sign.self != EmptyView.self, strong = on || acts
        Button(action: action) {
            HStack(spacing: 6) {
                sign
                HStack(spacing: 5) {
                    Text(word)
                        .foregroundStyle(strong ? .ink : .ink2)
                    if let count {
                        Text(verbatim: num(count))
                            .monospacedDigit()
                            .foregroundStyle(.ink3)
                            .contentTransition(.numericText())
                    }
                }
            }
            .font(.token(Tokens.Typography.body, weight: .medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.leading, (signed ? 11 : Self.inset) - (tight ? 2 : 0))
            .padding(.trailing, Self.inset - (tight ? 3 : 0))
            .frame(minHeight: 34)
            .background(strong ? .chosen : .press, in: Capsule())
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension WordCapsule where Sign == EmptyView {
    init(word: String, count: Int? = nil, on: Bool = false, acts: Bool = false, action: @escaping () -> Void) {
        self.init(word: word, count: count, on: on, acts: acts, sign: { EmptyView() }, action: action)
    }
}
