import SwiftUI

/// The keyboard shortcuts (iPad, or any device with a keyboard), as Settings → Keyboard shortcuts lists them on the web:
/// in two columns under the groups' small names, in one where the page is narrow or the text very large.
struct ShortcutsView: View {
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsWide) private var wide
    @Environment(\.dynamicTypeSize) private var typeSize
    private let offer = AIOffer.shared

    private var groups: [(title: String, items: [(keys: String, what: String)])] {
        [
            ("Anywhere", [("N", "New task")] + (offer.voice == true ? [("V", "Speak your tasks")] : []) + [
                ("F", "Focus: one task at a time"),
                ("T", "Go to today"),
                ("← →", "Previous / next"),
                ("D W M", "Day, week, month"),
                ("G", "Goals"),
            ] + (Features.roadmap ? [("R", "Roadmap")] : []) + [
                ("A", "Analytics"),
                ("[", "Show or hide the sidebar"),
                ("]", "Show or hide the AI summary"),
                ("⌘ Z", "Undo the last action"),
                ("?", "Keyboard shortcuts"),
                (",", "Settings"),
            ]),
            ("In a list", [
                ("↑ ↓", "Select a task"),
                ("⌥ ↑ ↓", "Move it up or down"),
                ("Space", "Complete"),
                ("↵", "Edit the title"),
                ("⌫", "Delete"),
                ("Esc", "Cancel or deselect"),
            ]),
            ("In focus", [
                ("Space", "Done"),
                ("→", "Later"),
                ("N", "Jot something down"),
                ("Esc", "Leave focus"),
            ]),
            // `PageKeys` on the page and on a goal open.
            ("In Goals", [
                ("← → ↑ ↓", "Go through the cards"),
                ("↵", "Open a goal"),
                ("↓", "What was done, in an open goal"),
                ("N", "New goal"),
                ("⌘ ↵", "Save"),
                ("Esc", "Close"),
            ]),
        ]
    }

    var body: some View {
        let beside = wide && !typeSize.isAccessibilitySize
        let layout = beside ? AnyLayout(HStackLayout(alignment: .top, spacing: 32)) : AnyLayout(VStackLayout(spacing: 28))
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                layout {
                    column(Array(groups.prefix(2)))
                    column(Array(groups.dropFirst(2)))
                }
                Text("Hold ⌘ to see them anytime.")
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
            }
            .padding(.horizontal, margin)
            .padding(.top, wide ? 4 : 6)
            .padding(.bottom, 28)
        }
        .settingsChrome("Keyboard shortcuts")
    }

    private func column(_ groups: [(title: String, items: [(keys: String, what: String)])]) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            ForEach(groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 0) {
                    Text(group.title)
                        .font(.token(wide ? Tokens.Typography.caption : Tokens.Typography.footnote, weight: .semibold))
                        .foregroundStyle(.ink3)
                        .padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(Array(group.items.enumerated()), id: \.offset) { i, item in
                        row(item.keys, item.what)
                            .overlay(alignment: .bottom) {
                                if i < group.items.count - 1 { Rectangle().fill(.line).frame(height: 1) }
                            }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func row(_ keys: String, _ what: String) -> some View {
        HStack(spacing: 16) {
            Text(what)
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                ForEach(keys.split(separator: " ").map(String.init), id: \.self) { Kbd(text: $0) }
            }
            .fixedSize()
        }
        .padding(.vertical, 6)
        .frame(minHeight: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(what): \(Self.spoken(keys))")
    }

    /// How VoiceOver reads the keys.
    private static func spoken(_ keys: String) -> String {
        let names = ["←": "left arrow", "→": "right arrow", "↑": "up arrow", "↓": "down arrow", "⌘": "command", "⌥": "option",
                     "↵": "return", "⌫": "delete", "Esc": "escape", "/": "slash", "[": "left bracket", "]": "right bracket", "?": "question mark", ",": "comma"]
        return keys.split(separator: " ").map { names[String($0)] ?? String($0) }.joined(separator: " ")
    }
}

/// A small key cap (the web's Kbd).
struct Kbd: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.token(Tokens.Typography.caption2, weight: .medium))
            .foregroundStyle(.ink3)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(.surface2, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.line, lineWidth: 1))
    }
}
