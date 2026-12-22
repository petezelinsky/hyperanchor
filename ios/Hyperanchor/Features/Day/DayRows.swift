import SwiftUI

// The day's rows other than its tasks, as the web's: "New task" (with the order and Speak), the folds, the quiet lines,
// what is suggested for the day and the tasks from earlier days. Every row lines up with the task cards: its mark where
// their box is (28 points in on iPhone, 12 on iPad), its words where theirs start (58 and 42).

/// The first row: a new task starts here, at the top; the order of the tasks and speaking them are at its other end.
struct DayNewTaskRow: View {
    let speaks: Bool
    let open: () -> Void

    @Environment(\.narrowWindow) private var narrow
    @TextScale(relativeTo: .callout) private var scale: CGFloat

    var body: some View {
        let wide = !narrow
        HStack(spacing: 8) {
            Button(action: open) {
                HStack(spacing: 0) {
                    Image(systemName: Icon.plus)
                        .font(.icon(11))
                        .foregroundStyle(.ink2)
                        .frame(width: 18, height: 18)
                        .background(.surface2, in: Circle())
                        .overlay(Circle().strokeBorder(.line, lineWidth: 1))
                        .frame(width: 30, alignment: .leading)
                        .accessibilityHidden(true)
                    Text("New task")
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(.ink3)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: (wide ? 48 : 50) * scale)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("New task")
            .accessibilityIdentifier("newTask")
            // At the end of the line: Speak — the web's chip with its word (the round button is the iPhone bar's).
            if speaks { SpeakButton(.full) }
        }
        .padding(.horizontal, wide ? 12 : TaskCard.mark)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: TaskCard.gap / 2, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

/// A folded group under the list (what is suggested, earlier days, done): a square with a chevron where the tasks' boxes
/// are, the name, how many. With `addAll` the group's end says what can be done with all of it instead.
struct DayFoldRow: View {
    let label: String
    let count: Int
    let open: Bool
    let identifier: String
    let toggle: () -> Void
    var addAll: (() -> Void)?

    @Environment(\.narrowWindow) private var narrow
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @TextScale(relativeTo: .footnote) private var scale: CGFloat

    var body: some View {
        // Large text: "Add all" gets a line of its own.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        layout {
            fold
            if let addAll {
                Button(action: addAll) {
                    HStack(spacing: 4) {
                        Image(systemName: Icon.plus)
                            .font(.icon(11))
                            .accessibilityHidden(true)
                        Text("Add all")
                    }
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.ink)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .padding(.trailing, narrow ? TaskCard.mark - 10 : 2)
                .accessibilityIdentifier("offers.addAll")
                .transition(.opacity)
            }
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: open)
        .listRowInsets(EdgeInsets(top: 8 - TaskCard.gap / 2, leading: 0, bottom: TaskCard.gap / 2, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private var fold: some View {
        Button(action: toggle) {
            HStack(spacing: 0) {
                Image(systemName: "chevron.right")
                    .font(.icon(10))
                    .foregroundStyle(.ink2)
                    .rotationEffect(.degrees(open ? 90 : 0))
                    .frame(width: 18, height: 18)
                    .background(.surface2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.line, lineWidth: 1))
                    .frame(width: 30, alignment: .leading)
                    .accessibilityHidden(true)
                Text(label)
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.ink2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if addAll == nil {
                    Text(verbatim: "\(count)")
                        .font(.token(Tokens.Typography.caption))
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .contentTransition(.numericText())
                        .transition(.opacity)
                }
            }
            .padding(.leading, narrow ? TaskCard.mark : 12)
            .padding(.trailing, addAll != nil ? 0 : narrow ? TaskCard.mark : 12)
            .frame(minHeight: max(44, (narrow ? 42 : 40) * scale))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(label), \(count)")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        .accessibilityIdentifier(identifier)
    }
}

/// A past day with tasks still open: one quiet line above the list, with the way to bring them to today.
struct DayLeftOpenNotice: View {
    let count: Int
    let move: () -> Void

    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        let words = Text("\(count) left open on this day")
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink2)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                words.lineLimit(1)
                DayMoveButton(label: "Move to today", action: move)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 4) {
                words
                DayMoveButton(label: "Move to today", action: move)
            }
        }
        .frame(minHeight: 32)
        .padding(.horizontal, narrow ? 16 : 12)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .accessibilityElement(children: .contain)
    }
}

/// Where nothing is left (or nothing was planned): one quiet sentence, where the words of a task would start.
struct DayClearedLine: View {
    let words: String

    @Environment(\.narrowWindow) private var narrow
    @ScaledMetric(relativeTo: .subheadline) private var height: CGFloat = 48

    var body: some View {
        Text(words)
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(.ink3)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .padding(.leading, narrow ? TaskCard.words : 42)
            .padding(.trailing, 16)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// The earlier days' first line, inside the fold: how the list is ordered, and the way to bring everything along.
struct DayEarlierHead: View {
    let count: Int
    let moveAll: () -> Void

    @Environment(\.narrowWindow) private var narrow
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let wide = !narrow
        // Large text: the button gets a line of its own.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text("Most recent first. Tick off, bring to today, or let go.")
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
                .frame(maxWidth: .infinity, alignment: .leading)
            // Bringing everything along is a choice made while looking at the list, not a button that's always there.
            DayMoveButton(label: count == 1 ? "Move to today" : "Move all to today", action: moveAll)
                .accessibilityIdentifier("moveToToday")
        }
        .frame(minHeight: 36)
        .padding(.leading, wide ? 12 : TaskCard.mark)
        .padding(.trailing, wide ? 2 : TaskCard.mark - 10)
        .padding(.top, 4)
        .padding(.bottom, 4 - TaskCard.gap / 2)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

/// A task from an earlier day, as a card of its own: its box, its title and when it was planned, "Today →" and delete
/// (as the web's: no size here).
struct DayEarlierRow: View {
    let task: TaskItem
    let today: DayKey
    /// The list's last card: the fold's space follows it.
    let foot: Bool
    let toggle: () -> Void
    let bring: () -> Void
    let delete: () -> Void

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(Router.self) private var router
    @Environment(GoalStore.self) private var goals
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The title's first line, which the box is centred on where the title takes several.
    @ScaledMetric(relativeTo: .body) private var line: CGFloat = 20

    var body: some View {
        let wide = !narrow
        Group {
            if typeSize.isAccessibilitySize {
                // Large text: the title gets the width, the buttons a line under it.
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 12) {
                        box.frame(height: line)
                        words
                    }
                    HStack(spacing: 12) {
                        Spacer(minLength: 0)
                        buttons
                    }
                }
            } else {
                HStack(spacing: 12) {
                    box
                    words
                    buttons
                }
            }
        }
        .padding(.vertical, 6)
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: 50)
        .background { TaskCardFace(done: task.done, picked: false) }
        .cardShape()
        .contextMenu { menu }
        .cardRow(wide: wide, bottom: foot ? 12 : TaskCard.gap / 2)
    }

    private var box: some View {
        TaskCheckbox(task: task, size: 18, toggle: toggle)
            .padding(-13)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(task.title)
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(task.done ? .ink3 : .ink)
                .lineLimit(typeSize.isAccessibilitySize ? 4 : 1)
            Text(when)
                .font(.token(Tokens.Typography.caption))
                .foregroundStyle(.ink3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityActions { menu.spoken }
    }

    /// The tasks' menu, as far as it applies: a task's words and parts aren't changed here.
    private var menu: TaskMenuItems {
        let actions = TaskActions(store: store, toaster: toaster, today: today)
        return TaskMenuItems(task: task, today: today, router: router, goals: goals, toggle: toggle,
                             setSize: { actions.setSize(task, $0) },
                             move: { actions.move(task, to: $0) },
                             delete: delete)
    }

    @ViewBuilder
    private var buttons: some View {
        DayMoveButton(label: "Today", action: bring)
            .accessibilityLabel("Move “\(task.title)” to today")
        Button(action: delete) {
            Image(systemName: "trash")
                .font(.icon(12))
                .foregroundStyle(.ink2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .padding(-8)
        .accessibilityLabel("Delete “\(task.title)”")
    }

    /// "Yesterday", "Wed, Nov 11", or "Mon, Oct 20, 2025" from another year.
    private var when: String {
        let d = task.date
        return Dates.relative(d, today: today) ?? Dates.medium(d) + (d.year != today.year ? ", \(d.year)" : "")
    }
}

/// "Show 40 more": the next of the earlier days' tasks (hundreds of old tasks cost nothing until someone asks).
struct DayShowMore: View {
    let count: Int
    let more: () -> Void

    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        Button(action: more) {
            Text("Show \(count) more")
                .font(.token(Tokens.Typography.caption, weight: .medium))
                .underline(color: .ink4)
                .foregroundStyle(.ink2)
                .frame(minHeight: 28, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, narrow ? TaskCard.mark : 12)
        .padding(.top, 4)
        .padding(.bottom, 12)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

/// A quiet button that brings tasks to today: "Move to today →" (the web's small plain button, in ink).
struct DayMoveButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label)
                Image(systemName: "arrow.right")
                    .font(.icon(11))
            }
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .padding(.vertical, -8)
    }
}
