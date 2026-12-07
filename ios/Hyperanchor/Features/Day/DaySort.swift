import SwiftUI

extension Icon {
    /// The order of a list: an arrow up beside an arrow down (the web's sort mark).
    static let order = "arrow.up.arrow.down"
}

/// The order of the day's tasks (the web's `SortButton`): a quiet sign while the order is the person's own; once the
/// tasks are sorted, a darker one with the order's name beside it where there's room (`named`), so a sorted list doesn't
/// look as if it were broken. A tap opens "Task order" — My order, Newest first, Name A–Z, Name Z–A, the current one
/// checked — and what dragging does. In Day, where the day has more than one task: at the end of iPad's "New task" line,
/// and in iPhone's bar, before the day's count.
struct DaySortButton: View {
    /// The order's name beside the sign while the tasks are sorted (iPhone's bar shows the sign alone, as the web does
    /// under 640 points).
    var named = false

    @Environment(Preferences.self) private var prefs
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if router.tab == .day, Self.shows(tasks: store.tasks(on: router.selected).count) {
            button
        }
    }

    /// The order matters where the day has more than one task, done ones included (the web's rule).
    static func shows(tasks count: Int) -> Bool { count > 1 }

    private var mine: Bool { prefs.sort.allowsReordering }
    private var showsName: Bool { named && !mine }

    private var button: some View {
        Menu {
            Section("Task order") {
                ForEach(TaskSort.options, id: \.self) { option in
                    Toggle(option.label, isOn: Binding(get: { prefs.sort == option }, set: { _ in choose(option) }))
                }
            }
            Section {
                Text(mine ? "Drag tasks to arrange them." : "Dragging is off while tasks are sorted.")
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: Icon.order)
                    .font(.system(size: 13, weight: .regular))
                if showsName {
                    Text(prefs.sort.label)
                        .font(.token(Tokens.Typography.footnote))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(mine ? .ink3 : .ink2)
            .padding(.leading, showsName ? 8 : 0)
            .padding(.trailing, showsName ? 10 : 0)
            .frame(minWidth: 28, minHeight: 28)
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .hoverEffect(.highlight)
            // A 44-point target around the 28-point mark.
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        // The orders in the web's sequence, wherever the menu opens.
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        // The mark lines up as the web's 28-point button does; its target reaches past it.
        .padding(.horizontal, showsName ? 0 : -8)
        .help("Task order")
        .accessibilityLabel("Task order: \(prefs.sort.label)")
        .accessibilityShowsLargeContentViewer { Label("Task order", systemImage: Icon.order) }
        .accessibilityIdentifier("day.order")
        .sensoryFeedback(.selection, trigger: prefs.sort)
    }

    /// The list moves into its new order.
    private func choose(_ option: TaskSort) {
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { prefs.sort = option }
    }
}
