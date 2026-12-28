import SwiftUI

/// The keyboard shortcuts (iPad, or any device with a keyboard), as Settings → Keyboard shortcuts lists them on the web:
/// in two columns under the groups' small names, in one where the page is narrow or the text very large.
struct ShortcutsView: View {
    @Environment(\.settingsMargin) private var margin
    @Environment(\.settingsWide) private var wide
    @Environment(\.dynamicTypeSize) private var typeSize
    private let offer = AIOffer.shared
    /// An iPhone (with a keyboard) has no sidebar and no summary beside its page.
    private let pad = UIDevice.current.userInterfaceIdiom == .pad

    /// (in English: they are translated as they are drawn)
    private var groups: [(title: String, items: [(keys: String, what: String)])] {
        [
            (mark("Anywhere"), [("N", mark("New task"))] + (offer.voice == true ? [("V", mark("Speak your tasks"))] : []) + [
                ("F", mark("Focus: one task at a time")),
                ("T", mark("Go to today")),
                ("← →", mark("Previous / next")),
                ("D W M", mark("Day, week, month")),
                ("G", mark("Goals")),
                ("R", mark("Roadmap")),
                ("A", mark("Analytics")),
            ] + (pad ? [("[", mark("Show or hide the sidebar")), ("]", mark("Show or hide the AI summary"))] : []) + [
                ("⌘ F", mark("Search")),
                ("⌘ Z", mark("Undo the last action")),
                ("?", mark("Keyboard shortcuts")),
                (",", mark("Settings")),
            ]),
            (mark("In a list"), [
                ("↑ ↓", mark("Select a task")),
                ("⌥ ↑ ↓", mark("Move it up or down")),
                ("Space", mark("Complete")),
                ("↵", mark("Edit the title")),
                ("⌫", mark("Delete")),
                ("Esc", mark("Cancel or deselect")),
            ]),
            (mark("In focus"), [
                ("Space", mark("Done")),
                ("→", mark("Later")),
                ("Esc", mark("Leave focus")),
            ]),
            // `PageKeys` on the page and on a goal open.
            (mark("In Goals"), [
                ("← → ↑ ↓", mark("From card to card")),
                ("↵", mark("Open a goal")),
                ("↓", mark("What was done, in an open goal")),
                ("N", mark("New goal")),
                ("⌘ ↵", mark("Save")),
                ("Esc", mark("Close")),
            ]),
        ]
    }

    var body: some View {
        let beside = wide && !typeSize.isAccessibilitySize
        let layout = beside ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: SettingsMetrics.gap))
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                layout {
                    column(Array(groups.prefix(2)))
                    column(Array(groups.dropFirst(2)))
                }
                .padding(.horizontal, margin)
                .padding(.top, 4)
                SettingsNote(text: tr("Hold ⌘ to see them anytime."))
            }
            .padding(.bottom, 24)
        }
        .settingsChrome(tr("Keyboard shortcuts"))
    }

    private func column(_ groups: [(title: String, items: [(keys: String, what: String)])]) -> some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.gap) {
            ForEach(groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 8) {
                    PartName(name: tr(group.title))
                        .padding(.horizontal, SettingsMetrics.inset)
                    VStack(spacing: 0) {
                        ForEach(Array(group.items.enumerated()), id: \.offset) { i, item in
                            row(item.keys, tr(item.what), last: i == group.items.count - 1)
                        }
                    }
                    .settingsCard()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// (lower than a setting's row: there is nothing here to press, only to read)
    private func row(_ keys: String, _ what: String, last: Bool) -> some View {
        HStack(spacing: 12) {
            Text(what)
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                ForEach(keys.split(separator: " ").map(String.init), id: \.self) { Kbd(text: $0 == "Space" ? tr("Space") : $0) }
            }
            .fixedSize()
        }
        .padding(.vertical, 7)
        .frame(minHeight: 38)
        .padding(.horizontal, SettingsMetrics.inset)
        .overlay(alignment: .bottom) { if !last { RowLine() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(what): \(Self.spoken(keys))")
    }

    /// How VoiceOver reads the keys.
    private static func spoken(_ keys: String) -> String {
        let names = ["←": mark("left arrow"), "→": mark("right arrow"), "↑": mark("up arrow"), "↓": mark("down arrow"),
                     "⌘": mark("command|key"), "⌥": mark("option|key"), "↵": mark("return|key"), "⌫": mark("delete|key"),
                     "Esc": mark("escape|key"), "Space": mark("Space"), "/": mark("slash"), "[": mark("left bracket"),
                     "]": mark("right bracket"), "?": mark("question mark"), ",": mark("comma")]
        return keys.split(separator: " ").map { names[String($0)].map { tr($0) } ?? String($0) }.joined(separator: " ")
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
