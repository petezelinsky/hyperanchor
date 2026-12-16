import SwiftUI

/// A task's size, XS to XXL, as a small outlined tag (the web's `SizeTag`); a dash while nobody has said. It is quiet
/// once the task is done, and while there is no size. A size Claude guessed looks the same as one the person picked
/// (as on the web): what tells them apart is said by VoiceOver and in "How big is it?".
struct SizeTag: View {
    let size: Int?
    var done = false
    /// The tag lit as the one picked in a list of sizes (black, the letters in white).
    var chosen = false

    @ScaledMetric(relativeTo: .caption2) private var scale: CGFloat = 1

    private var quiet: Bool { done || size == nil }

    var body: some View {
        // The tag grows a little with the text, never so much that it pushes a title out of its row.
        let s = min(max(scale, 1), 1.35)
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Text(verbatim: size.map(Sizes.name) ?? "–")
            .font(.system(size: 10.5 * s, weight: .semibold))
            .tracking(0.2)
            .monospacedDigit()
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(chosen ? Color.surface : quiet ? Color.ink4 : Color.ink2)
            .frame(width: 32 * s, height: 18 * s)
            .background(chosen ? Color.ink : Color.clear, in: shape)
            .overlay { if !chosen { shape.strokeBorder(quiet ? Color.line : Color.line2, lineWidth: 1) } }
            .accessibilityHidden(true)
    }

    /// What a size means, for VoiceOver and the menu: "Some effort, about an hour".
    static func meaning(_ size: Int) -> String {
        "\(Sizes.words[size]), \(Sizes.times[size])"
    }

    /// What VoiceOver says for a size that can be changed (`SizeButton` on the web).
    static func label(_ size: Int?, by: SizeBy?) -> String {
        guard let size else { return "Size: none. Set it" }
        return by == .ai
            ? "Size \(Sizes.name(size)): \(Sizes.words[size]), Claude's guess. Change"
            : "Size \(Sizes.name(size)): \(Sizes.words[size]). Change"
    }
}

/// "How big is it?": the six sizes, each with its word and its time, the current one ticked. Picking one makes it the
/// person's own (Claude never guesses over it). `note` is the quiet line under the sizes (what Claude guessed, and why).
struct SizeChoices: View {
    let current: Int?
    var note: String?
    let pick: (Int) -> Void

    var body: some View {
        Section {
            ForEach(Array(Sizes.names.indices), id: \.self) { i in
                Toggle(isOn: Binding(get: { current == i }, set: { _ in pick(i) })) {
                    Text(verbatim: "\(Sizes.names[i])  \(Sizes.words[i])")
                    Text(Sizes.times[i])
                }
                .accessibilityIdentifier("size.\(Sizes.names[i])")
            }
        } header: {
            if let note { Text(note) }
        }
    }

    /// The quiet line for a task's size: said only while the size is Claude's guess.
    static func note(for task: TaskItem) -> String? {
        task.size != nil && task.sizeBy == .ai ? "Claude's guess. Your pick replaces it." : nil
    }
}

/// "How big is it?" as a submenu of a task's menu.
struct SizeMenu: View {
    let task: TaskItem
    let pick: (Int) -> Void

    var body: some View {
        Menu {
            SizeChoices(current: task.size, note: SizeChoices.note(for: task), pick: pick)
        } label: {
            Label("How big is it?", systemImage: "ruler")
        }
    }
}

/// A task's (or a part's) size as a button: the tag, with a 44-point target that takes no room of its own. A tap opens
/// "How big is it?".
struct SizeButton: View {
    let size: Int?
    var by: SizeBy?
    var done = false
    var note: String?
    let pick: (Int) -> Void

    var body: some View {
        Menu {
            SizeChoices(current: size, note: note, pick: pick)
        } label: {
            SizeTag(size: size, done: done)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .padding(.horizontal, -6)
        .padding(.vertical, -13)
        .accessibilityLabel(SizeTag.label(size, by: by))
        .accessibilityIdentifier("size.button")
    }
}
