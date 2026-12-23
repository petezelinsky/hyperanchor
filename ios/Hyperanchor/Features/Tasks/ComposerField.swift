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

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> TitleTextView {
        let view = TitleTextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textColor = Tokens.ink.uiColor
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
        return CGSize(width: width, height: view.settle(width: width))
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
                if title.isLonger(than: TaskItem.titleMax) || title.contains(where: \.isNewline) { view.text = TitleTyping.oneLine(title) }
            }
            telling = true
            field.text = view.text
            telling = false
        }
    }
}

/// The text view inside: as tall as its title up to four lines, then it scrolls and keeps the cursor in view. Knows Esc.
final class TitleTextView: UITextView {
    static let mostLines = 4

    var onEscape: () -> Void = {}
    /// Four lines of the font, as the text view lays them out.
    private var tallest: CGFloat = 0
    /// The size and the scrolling of the last layout.
    private var laidOut: (size: CGSize, scrolls: Bool) = (.zero, false)

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        textContainerInset = .zero
        self.textContainer.lineFragmentPadding = 0
        isScrollEnabled = false
        showsVerticalScrollIndicator = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var font: UIFont? {
        didSet {
            guard let font else { return }
            // The space between lines counts too: `lineHeight` leaves it out, and the fourth line would be cut.
            let lines = Array(repeating: "A", count: Self.mostLines).joined(separator: "\n") as NSString
            let room = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
            tallest = lines.boundingRect(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading],
                                         attributes: [.font: font], context: nil).height
        }
    }

    /// The height the title takes at this width. Past four lines it scrolls. (Half a line to spare: an emoji makes its
    /// line a little taller, and four such lines still fit whole.)
    func settle(width: CGFloat) -> CGFloat {
        let whole = sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let scrolls = whole > tallest + tallest / CGFloat(Self.mostLines * 2)
        if isScrollEnabled != scrolls {
            isScrollEnabled = scrolls
            setNeedsLayout()
        }
        return ceil(scrolls ? tallest : whole)
    }

    /// The size tag coming in makes the field narrower and the title a line longer: the cursor would be left below the
    /// edge, as the system follows it only while typing.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard laidOut != (bounds.size, isScrollEnabled) else { return }
        laidOut = (bounds.size, isScrollEnabled)
        if !isScrollEnabled {
            if contentOffset != .zero { contentOffset = .zero }
        } else if isFirstResponder {
            UIView.performWithoutAnimation { scrollRangeToVisible(selectedRange) }
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(escaped))
        escape.wantsPriorityOverSystemBehavior = true
        return (super.keyCommands ?? []) + [escape]
    }

    @objc private func escaped() { onEscape() }
}
