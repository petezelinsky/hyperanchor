import SwiftUI

/// The keyboard shortcuts (iPad with a keyboard), as Settings lists them on the web (`Shortcuts` in SettingsSheet.tsx):
/// what works anywhere, and the Roadmap's few keys under it; then what works in a list and in focus. Two columns where
/// the window is wide enough, one under the other where it isn't.
struct ShortcutsView: View {
    @Environment(\.settingsMargin) private var margin
    private let offer = AIOffer.shared

    private typealias KeyGroup = (title: String, items: [(keys: String, what: String)])

    private var anywhere: KeyGroup {
        var items: [(keys: String, what: String)] = [("N", "New task")]
        if offer.voice == true { items.append(("V", "Speak your tasks")) }
        items += [
            ("F", "Focus: one task at a time"),
            ("/", "Search all tasks"),
            ("T", "Go to today"),
            ("← →", "Previous / next"),
            ("D W M", "Day, week, month"),
            ("G", "Goals"),
            ("R", "Roadmap"),
            ("A", "Analytics"),
            ("[", "Show or hide the sidebar"),
            ("⌘ Z", "Undo the last action"),
            ("?", "Keyboard shortcuts"),
            (",", "Settings"),
        ]
        return ("Anywhere", items)
    }

    /// The map's own keys, once it has the keyboard; Esc closes what is open there, as everywhere.
    private let roadmap: KeyGroup = ("On the Roadmap", [
        ("↑ ↓", "Later / earlier"),
        ("+ −", "Zoom in or out"),
        ("← →", "From goal to goal"),
    ])

    private let list: KeyGroup = ("In a list", [
        ("↑ ↓", "Select a task"),
        ("⌥ ↑ ↓", "Move it up or down"),
        ("Space", "Complete"),
        ("↵", "Edit the title"),
        ("⌫", "Delete"),
        ("Esc", "Cancel or deselect"),
    ])

    private let focus: KeyGroup = ("In focus", [
        ("Space", "Done"),
        ("→", "Later"),
        ("N", "Jot something down"),
        ("Esc", "Leave focus"),
    ])

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 32) {
                        column([anywhere, roadmap])
                            .frame(minWidth: 220, maxWidth: .infinity, alignment: .topLeading)
                        column([list, focus])
                            .frame(minWidth: 220, maxWidth: .infinity, alignment: .topLeading)
                    }
                    column([anywhere, roadmap, list, focus])
                }
                Text("Hold ⌘ to see them anytime.")
                    .font(.token(Tokens.Typography.caption))
                    .foregroundStyle(.ink3)
                    .padding(.top, 20)
            }
            .padding(.horizontal, margin)
            .padding(.top, 4)
            .padding(.bottom, 20)
        }
        .settingsChrome("Keyboard shortcuts")
    }

    private func column(_ groups: [KeyGroup]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(groups.enumerated()), id: \.offset) { g, group in
                SettingsGroup(label: group.title, first: g == 0) {
                    ForEach(Array(group.items.enumerated()), id: \.offset) { i, item in
                        HStack(spacing: 12) {
                            Text(item.what)
                                .font(.token(Tokens.Typography.footnote))
                                .foregroundStyle(.ink2)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            HStack(spacing: 4) {
                                ForEach(item.keys.split(separator: " ").map(String.init), id: \.self) { Kbd(text: $0) }
                            }
                        }
                        .frame(minHeight: 34)
                        .overlay(alignment: .top) {
                            if i > 0 { Rectangle().fill(.line).frame(height: 1) }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(item.what): \(Self.spoken(item.keys))")
                    }
                }
            }
        }
    }

    /// How VoiceOver reads the keys.
    private static func spoken(_ keys: String) -> String {
        let names = ["←": "left arrow", "→": "right arrow", "↑": "up arrow", "↓": "down arrow", "⌘": "command", "⌥": "option",
                     "↵": "return", "⌫": "delete", "Esc": "escape", "/": "slash", "[": "left bracket", "?": "question mark", ",": "comma",
                     "+": "plus", "−": "minus"]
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
