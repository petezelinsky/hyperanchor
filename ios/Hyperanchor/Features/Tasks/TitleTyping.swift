import SwiftUI

/// A title: one line, in a field that grows with it. Return there means "add" or "done" (`onReturn`), never a second
/// line — though a field that grows takes the on-screen keyboard's Return as a line break, and only a hardware
/// keyboard's as a submit. Lines pasted in become one line. Used wherever a title is written or edited this way; the
/// font, the focus and the rest are set on it as on any text field.
///
/// `onReturn` finds the title in `text`. Where it clears the field (a task was added), whatever was typed after Return
/// starts the next title.
struct TitleField: View {
    private let label: String
    @Binding private var text: String
    private let prompt: Text?
    private let tracking: CGFloat
    private let onReturn: () -> Void
    @State private var typing = Typing()
    @FocusState private var here: Bool

    /// `tracking`: letters set closer than the font has them.
    init(_ label: String, text: Binding<String>, prompt: Text? = nil, tracking: CGFloat = 0, onReturn: @escaping () -> Void) {
        self.label = label
        _text = text
        self.prompt = prompt
        self.tracking = tracking
        self.onReturn = onReturn
    }

    var body: some View {
        TextField(label, text: written, prompt: prompt, axis: .vertical)
            .tracking(tracking)
            .focused($here)
            // A goal's title (it has a `tracking` of its own): the page takes a letter in at once, not at the end of the turn. The letters
            // stand as they are set from their first frame, and VoiceOver, which reads the page the moment something is typed, doesn't
            // find it with the words from before. (SwiftUI would put those back into the field then, and the next letter was lost.)
            .onReceive(NotificationCenter.default.publisher(for: UITextView.textDidChangeNotification)) { note in
                if here, tracking != 0, let field = note.object as? UITextView { field.window?.layoutIfNeeded() }
            }
            .onChange(of: text) { _, now in landed(now) }
            // A hardware keyboard's Return: a submit, with no line break. (Were a system to send both for one press
            // of the key, the press still counts once.)
            .onSubmit {
                if Date.now.timeIntervalSince(typing.returnedAt) > 0.05 { onReturn() }
            }
    }

    /// What the field writes goes through as it is, line breaks and all, and is put right once it has landed
    /// (`landed`). Changing the words while the field is still writing them doesn't hold: SwiftUI writes each change
    /// twice, and the second time would bring back whatever Return had just cleared.
    private var written: Binding<String> {
        Binding(
            get: { text },
            set: { next in
                typing.read.wrote(next, over: text)
                text = next
            }
        )
    }

    private func landed(_ now: String) {
        guard let settled = typing.read.settle(now) else { return }
        for title in settled.returned {
            text = title
            typing.returnedAt = .now
            onReturn()
            // Return ended an edit and the words stay: nothing typed after it belongs to them.
            guard text.isEmpty else { return }
        }
        if settled.returned.isEmpty || !settled.rest.isEmpty { text = settled.rest }
    }

    /// Kept by reference: noting what the keyboard did is nothing to draw the field again for.
    @MainActor
    private final class Typing {
        var read = TitleTyping()
        /// When Return last arrived as a line break.
        var returnedAt = Date.distantPast
    }
}

/// What the keyboard is doing to a title, from the moment the field writes a change to the moment the change has
/// landed (the page has caught up with it): which changes were Return, and what becomes of other line breaks.
struct TitleTyping {
    /// What a landed change comes to.
    struct Settled: Equatable {
        /// The titles Return was pressed on, in the order pressed. (More than one only when the keyboard ran ahead
        /// of the page.)
        var returned: [String] = []
        /// What the field is left with: the title put right or, after Return, what was typed since.
        var rest: String
    }

    /// The titles Return was pressed on, in changes that haven't landed yet.
    private(set) var returned: [String] = []
    /// What the field held right after the last of those Returns: anything after it was typed since.
    private var consumed: String?

    /// One line break added and nothing else changed: Return, wherever the cursor stood.
    static func isReturn(_ next: String, after old: String) -> Bool {
        guard next.count == old.count + 1 else { return false }
        // Past what the two start with alike comes the one character added.
        var n = next.startIndex
        var o = old.startIndex
        while o < old.endIndex, next[n] == old[o] {
            n = next.index(after: n)
            o = old.index(after: o)
        }
        return next[n].isNewline && next[next.index(after: n)...] == old[o...]
    }

    /// A correction the keyboard worked out for the first words and applies late, over everything typed since: "Book" over
    /// "Book dentist". A very fast hand (or a busy phone) gets them, and the rest of the title would be gone.
    static func isLate(_ correction: String, over words: String) -> Bool {
        let first = correction.trimmingCharacters(in: .whitespaces)
        guard !first.isEmpty, words.count > first.count, words.lowercased().hasPrefix(first.lowercased()) else { return false }
        return words.dropFirst(first.count).first?.isWhitespace == true
            && !words.dropFirst(first.count).allSatisfy(\.isWhitespace)
    }

    /// A title is one line, within what the server takes: line breaks that came with pasted or dictated words become
    /// spaces.
    static func oneLine(_ text: String) -> String {
        let line = text.contains(where: \.isNewline) ? text.split(whereSeparator: \.isNewline).joined(separator: " ") : text
        return line.cut(to: TaskItem.titleMax)
    }

    /// The field wrote `next` over `old`. (A word the keyboard corrects as Return is pressed is written first, the line
    /// break after it; the same change written a second time says nothing new.)
    mutating func wrote(_ next: String, over old: String) {
        guard Self.isReturn(next, after: old) else { return }
        if let consumed, old.hasPrefix(consumed) {
            // A second Return before the first has landed: its title is what was typed in between.
            returned.append(Self.oneLine(String(old.dropFirst(consumed.count))))
        } else {
            returned = [Self.oneLine(old)]
        }
        consumed = next
    }

    /// The change has landed as `now`: the Returns pressed and what the field is to hold instead. Nil: nothing was
    /// pressed and the title stands as it is.
    mutating func settle(_ now: String) -> Settled? {
        defer {
            returned = []
            consumed = nil
        }
        guard now.contains(where: \.isNewline) else {
            return now.isLonger(than: TaskItem.titleMax) ? Settled(rest: Self.oneLine(now)) : nil
        }
        guard !returned.isEmpty, let consumed else { return Settled(rest: Self.oneLine(now)) }
        let since = now.hasPrefix(consumed) ? String(now.dropFirst(consumed.count)) : ""
        return Settled(returned: returned, rest: Self.oneLine(since))
    }
}
