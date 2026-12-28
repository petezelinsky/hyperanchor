import SwiftUI

/// The foot of a task that is opened, while it is still to be done: what its size stands for, and Focus, which
/// takes this task up at once, the rest of the day waiting behind it. Focus is a thing to do with a task, so it stands on the
/// task: tapped, it is there, right under the finger (the long press has it too).
struct OpenedFoot: View {
    let task: TaskItem
    /// Claude's offer to split it stands over this, and ends with buttons of its own: Focus stands in their line.
    var offered = false

    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store

    static func shows(_ task: TaskItem, picked: Bool, editing: Bool) -> Bool { picked && !editing && !task.done }

    /// As high as those buttons, and the room the offer keeps under them.
    private static let line: CGFloat = 44, under: CGFloat = 14

    var body: some View {
        HStack(spacing: 8) {
            if !offered, let time = task.size?.time {
                Text(time.prefix(1).uppercased() + time.dropFirst())
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
                    // (Other languages say it longer: it takes a second line there rather than be cut.)
                    .lineLimit(Language.shared.current == .en ? 1 : 2)
                    .minimumScaleFactor(0.75)
            }
            Spacer(minLength: 0)
            if !offered, task.parts == nil {
                Button { router.goalPick = GoalPick(task: task.id, inWindow: router.roadmapSheet, what: .run) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "repeat").font(.icon(12))
                        // (One that repeats says how often.)
                        Text(Run.Mark(task.id).map { RunWords.days($0.days, short: true) } ?? tr("Repeat|button"))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                .fixedSize()
                .accessibilityHint(tr("Puts it on many days"))
                .accessibilityIdentifier("task.repeat")
            }
            Button { router.startFocus(on: task.date, hasOpen: true, first: task.id) } label: {
                HStack(spacing: 6) {
                    FocusGlyph(size: 18, line: 1.42)
                    Text(tr("Focus"))
                }
            }
            .buttonStyle(SecondaryButtonStyle(compact: true))
            .fixedSize()
            .accessibilityHint(tr("One task at a time, this one first"))
            .accessibilityIdentifier("task.focus")
        }
        .frame(minHeight: Self.line)
        .padding(.leading, TaskCard.column)
        // (its end under the size's, as far from the card's foot as from its side)
        .padding(.trailing, 6)
        .padding(.bottom, 7)
        .padding(.top, offered ? -(Self.line + Self.under) : -4)
    }
}
