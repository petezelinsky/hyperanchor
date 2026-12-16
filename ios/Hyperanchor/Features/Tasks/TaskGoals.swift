import SwiftUI

/// "A step towards": a submenu of a task's menu with the goals in progress (the one the task is tied to stays listed,
/// reached or not). The goal it is a step of is ticked; picking that one again unties it (the web's task menu).
struct GoalMenu: View {
    let task: TaskItem
    let tie: (String?) -> Void

    @Environment(GoalStore.self) private var goals

    var body: some View {
        let list = goals.goals.filter { !$0.isReached || $0.id == task.goalID }
        if !list.isEmpty {
            Menu {
                ForEach(list) { goal in
                    Toggle(Self.short(goal.title), isOn: Binding(
                        get: { task.goalID == goal.id },
                        set: { on in tie(on ? goal.id : nil) }
                    ))
                }
            } label: {
                Label("A step towards", systemImage: Icon.goals)
            }
            .accessibilityIdentifier("task.goal")
        }
    }

    /// A goal's title as a menu shows it: 32 characters at most.
    static func short(_ title: String) -> String {
        title.count > 32 ? String(title.prefix(31)) + "…" : title
    }
}

/// The goal a task is a step of, as the word at the end of its row: gray, one line.
struct GoalWord: View {
    let title: String
    var caption = false

    var body: some View {
        Text(title)
            .font(.token(caption ? Tokens.Typography.caption : Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
            .lineLimit(1)
            .accessibilityLabel("Goal: \(title)")
    }
}

extension GoalStore {
    /// The title of the goal a task is a step of, if it has one the app knows.
    func title(of task: TaskItem) -> String? {
        task.goalID.flatMap { goal($0)?.title }
    }
}
