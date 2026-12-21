import SwiftUI

/// The keyboard shortcuts (iPad, or any device with a keyboard), as Settings → Keyboard shortcuts lists them on the web.
struct ShortcutsView: View {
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
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element.title) { n, group in
                    SettingsGroup(title: group.title, first: n == 0) {
                        ForEach(Array(group.items.enumerated()), id: \.offset) { i, item in
                            SettingsRow(title: item.what, last: i == group.items.count - 1) {
                                HStack(spacing: 4) {
                                    ForEach(item.keys.split(separator: " ").map(String.init), id: \.self) { Kbd(text: $0) }
                                }
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(item.what): \(Self.spoken(item.keys))")
                        }
                    }
                }
                SettingsNote(text: "Hold ⌘ to see them anytime.")
            }
            .padding(.bottom, 24)
        }
        .settingsChrome("Keyboard shortcuts")
    }

    /// How VoiceOver reads the keys.
    private static func spoken(_ keys: String) -> String {
        let names = ["←": "left arrow", "→": "right arrow", "↑": "up arrow", "↓": "down arrow", "⌘": "command", "⌥": "option",
                     "↵": "return", "⌫": "delete", "Esc": "escape", "/": "slash", "[": "left bracket", "?": "question mark", ",": "comma"]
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
