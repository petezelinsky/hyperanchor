import SwiftUI
import UIKit

/// The field of the bar at the bottom: a title, one line that grows to four and then scrolls. Return there means "add"
/// and never reaches the words: the text view asks before every change and is told no, so nothing is laid out two lines
/// tall, no word is corrected twice, and the keyboard stays where it is for the next task. (A SwiftUI field takes Return
/// as a line break first and can only put it right afterwards.) Lines pasted or dictated in become one line.
/// The font follows the text size around it; the focus is set on it as on any field.
struct ComposerField: UIViewRepresentable {
    @Binding var text: String
    /// The type step's Dynamic Type style.
    let style: UIFont.TextStyle
    /// What VoiceOver calls the field, and says about it.
    let spoken: String
    let hint: String
    let identifier: String
    /// Return, from either keyboard. Where it clears `text`, the field is empty before the next key arrives.
    let onReturn: () -> Void
    /// Esc on a hardware keyboard.
    let onEscape: () -> Void

    private static let mostLines: CGFloat = 4

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> TitleTextView {
        let view = TitleTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textColor = Tokens.ink.uiColor
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.showsVerticalScrollIndicator = false
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.accessibilityIdentifier = identifier
        return view
    }

    func updateUIView(_ view: TitleTextView, context: Context) {
        context.coordinator.field = self
        let size = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(context.environment.dynamicTypeSize))
        let font = UIFont.preferredFont(forTextStyle: style, compatibleWith: size)
        if view.font != font { view.font = font }
        if view.accessibilityLabel != spoken { view.accessibilityLabel = spoken }
        if view.accessibilityHint != hint { view.accessibilityHint = hint }
        view.onEscape = onEscape
        context.coordinator.show(text, in: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: TitleTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let whole = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let most = (view.font?.lineHeight ?? 0) * Self.mostLines
        let scrolls = whole > most + 1
        if view.isScrollEnabled != scrolls { view.isScrollEnabled = scrolls }
        return CGSize(width: width, height: ceil(min(whole, most)))
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var field: ComposerField
        /// The field is passing on what was typed. Setting the page's words lets a waiting update run first, one still made
        /// for the words before (empty, right after Return): it must not wipe the letter just typed.
        private var telling = false

        init(_ field: ComposerField) { self.field = field }

        /// Puts the page's words in the field, unless they are the ones it holds (the cursor stays where it is).
        func show(_ words: String, in view: UITextView) {
            guard !telling, view.text != words else { return }
            view.text = words
        }

        func textView(_ view: UITextView, shouldChangeTextIn range: NSRange, replacementText next: String) -> Bool {
            guard next.contains(where: \.isNewline) else {
                let over = (view.text as NSString).substring(with: range)
                return view.selectedRange.length > 0 || !TitleTyping.isLate(next, over: over)
            }
            if next.count == 1 {
                // While a word is still being composed (Japanese, Chinese), Return only settles it.
                guard view.markedTextRange == nil else { return true }
                field.onReturn()
                show(field.text, in: view)
            } else if let start = view.position(from: view.beginningOfDocument, offset: range.location),
                      let end = view.position(from: start, offset: range.length),
                      let place = view.textRange(from: start, to: end) {
                view.replace(place, withText: TitleTyping.oneLine(next))
            }
            return false
        }

        func textViewDidChange(_ view: UITextView) {
            if view.markedTextRange == nil {
                let title = view.text ?? ""
                if title.count > TaskItem.titleMax || title.contains(where: \.isNewline) { view.text = TitleTyping.oneLine(title) }
            }
            telling = true
            field.text = view.text
            telling = false
        }
    }
}

/// A text view that knows Esc.
final class TitleTextView: UITextView {
    var onEscape: () -> Void = {}

    override var keyCommands: [UIKeyCommand]? {
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escaped))
        escape.wantsPriorityOverSystemBehavior = true
        return (super.keyCommands ?? []) + [escape]
    }

    @objc private func escaped() { onEscape() }
}
