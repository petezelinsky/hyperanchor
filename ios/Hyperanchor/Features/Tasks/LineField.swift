import SwiftUI
import UIKit

/// One line whose Return hands the words over and keeps the keyboard: things are written one after another, and what is
/// typed after Return already belongs to the next. (A SwiftUI field gives the keyboard up at every Return and can only
/// ask for it back: it goes down and comes up again, and the letters typed meanwhile are lost.) The font follows the text
/// size around it; the focus is set on it as on any field.
struct LineField: UIViewRepresentable {
    @Binding var text: String
    let prompt: String
    /// The type step's Dynamic Type style.
    let style: UIFont.TextStyle
    var ink = Tokens.ink
    /// The most characters it takes.
    let most: Int
    let returnKey: UIReturnKeyType
    /// What VoiceOver calls the field.
    let spoken: String
    let identifier: String
    /// Return, from either keyboard. Where it clears `text`, the field is empty before the next key arrives.
    let onReturn: () -> Void
    /// Esc on a hardware keyboard.
    let onEscape: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> LineTextField {
        let view = LineTextField()
        view.delegate = context.coordinator
        view.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        view.textColor = ink.uiColor
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.accessibilityIdentifier = identifier
        return view
    }

    func updateUIView(_ view: LineTextField, context: Context) {
        context.coordinator.field = self
        let size = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(context.environment.dynamicTypeSize))
        let font = UIFont.preferredFont(forTextStyle: style, compatibleWith: size)
        if view.font != font { view.font = font }
        if view.attributedPlaceholder?.string != prompt {
            view.attributedPlaceholder = NSAttributedString(string: prompt, attributes: [.foregroundColor: Tokens.ink3.uiColor])
        }
        if view.accessibilityLabel != spoken { view.accessibilityLabel = spoken }
        if view.returnKeyType != returnKey {
            view.returnKeyType = returnKey
            if view.isFirstResponder { view.reloadInputViews() }
        }
        view.onEscape = onEscape
        context.coordinator.show(text, in: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: LineTextField, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        return CGSize(width: width, height: view.intrinsicContentSize.height)
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var field: LineField
        /// The field is passing on what was typed: an update still made for the words before must not wipe it (as in
        /// `ComposerField`).
        private var telling = false

        init(_ field: LineField) { self.field = field }

        func show(_ words: String, in view: UITextField) {
            guard !telling, view.text != words else { return }
            view.text = words
        }

        @objc func changed(_ view: UITextField) {
            if view.markedTextRange == nil, let words = view.text, words.isLonger(than: field.most) { view.text = words.cut(to: field.most) }
            telling = true
            field.text = view.text ?? ""
            telling = false
        }

        func textField(_ view: UITextField, shouldChangeCharactersIn range: NSRange, replacementString next: String) -> Bool {
            let over = ((view.text ?? "") as NSString).substring(with: range)
            return view.selectedTextRange?.isEmpty == false || !TitleTyping.isLate(next, over: over)
        }

        func textFieldShouldReturn(_ view: UITextField) -> Bool {
            field.onReturn()
            show(field.text, in: view)
            return false
        }
    }
}

/// The text field inside. Knows Esc.
final class LineTextField: UITextField {
    var onEscape: () -> Void = {}

    override var keyCommands: [UIKeyCommand]? {
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escaped))
        escape.wantsPriorityOverSystemBehavior = true
        return (super.keyCommands ?? []) + [escape]
    }

    @objc private func escaped() { onEscape() }
}
