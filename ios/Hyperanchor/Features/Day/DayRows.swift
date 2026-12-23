import SwiftUI

// The day's rows other than its tasks, as the web's: "New task" (with Speak), the groups that fold and the quiet lines.
// Every row lines up with the task cards: its mark where their box is (28 points in on iPhone, 12 on iPad), its words where
// theirs start (58 and 42).

/// The first row: a new task starts here, at the top; speaking them is at its other end.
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
                    MarkTile(Icon.plus)
                        .frame(width: 30, alignment: .leading)
                    Text("New task")
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(.ink2)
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

/// A group under the list that folds (what is suggested, earlier days, done): a circle with a chevron where the tasks'
/// boxes are, the name, and at its end how many it holds or, while it is open, what can be done with all of them (`whole`).
struct DayFoldRow: View {
    /// What can be done with all of a group at once.
    enum Whole {
        /// "Add all": everything suggested becomes a task of the day.
        case add(() -> Void)
        /// "Move all to today": every task left open on an earlier day.
        case move(() -> Void)
    }

    let label: String
    let count: Int
    let open: Bool
    let identifier: String
    let toggle: () -> Void
    var whole: Whole?

    @Environment(\.narrowWindow) private var narrow
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @TextScale(relativeTo: .footnote) private var scale: CGFloat

    var body: some View {
        // Large text: what can be done with all of it gets a line of its own.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let whole = open ? whole : nil
        layout {
            fold(counts: whole == nil)
            if let whole {
                button(whole)
                    .padding(.trailing, (narrow ? TaskCard.mark : 12) - QuietButtonStyle.inset)
                    .transition(.opacity)
            }
        }
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: open)
        .listRowInsets(EdgeInsets(top: 8 - TaskCard.gap / 2, leading: 0, bottom: TaskCard.gap / 2, trailing: 0))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    @ViewBuilder
    private func button(_ whole: Whole) -> some View {
        switch whole {
        case .add(let add):
            Button(action: add) {
                HStack(spacing: 4) {
                    Image(systemName: Icon.plus)
                        .font(.icon(11))
                        .accessibilityHidden(true)
                    Text("Add all")
                }
            }
            .buttonStyle(QuietButtonStyle())
            .accessibilityIdentifier("offers.addAll")
        case .move(let move):
            DayMoveButton(label: "Move all to today", action: move)
                .accessibilityIdentifier("moveToToday")
        }
    }

    /// `counts`: how many there are, at the line's end.
    private func fold(counts: Bool) -> some View {
        Button(action: toggle) {
            HStack(spacing: 0) {
                MarkTile("chevron.right", turned: open ? 90 : 0)
                    .frame(width: 30, alignment: .leading)
                Text(label)
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.ink2)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if counts {
                    Text(verbatim: "\(count)")
                        .font(.token(Tokens.Typography.caption))
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .contentTransition(.numericText())
                        .transition(.opacity)
                }
            }
            .padding(.leading, narrow ? TaskCard.mark : 12)
            .padding(.trailing, !counts ? 0 : narrow ? TaskCard.mark : 12)
            .frame(minHeight: max(44, (narrow ? 42 : 40) * scale))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("\(label), \(count)")
        .accessibilityValue(open ? "Expanded" : "Collapsed")
        .accessibilityIdentifier(identifier)
    }
}

extension Preferences {
    /// "Done" under a day's list opens or folds away, on every day alike.
    func foldCompleted() {
        let opening = !completedExpanded
        animated(TaskActions.motion(opening ? Motion.out() : Motion.in(Tokens.Motion.base))) { completedExpanded = opening }
    }
}

/// A past day with tasks still open: one quiet line above the list, its words where the boxes are, with the way to bring
/// them to today.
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
            VStack(alignment: .leading, spacing: 0) {
                words
                DayMoveButton(label: "Move to today", action: move)
                    .padding(.leading, -QuietButtonStyle.inset)
            }
        }
        .frame(minHeight: 44)
        .padding(.leading, narrow ? TaskCard.mark : 12)
        .padding(.trailing, narrow ? TaskCard.margin : 12)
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

/// "Show 40 more": the next of the earlier days' tasks (hundreds of old tasks cost nothing until someone asks), where the
/// words of a task would start.
struct DayShowMore: View {
    let count: Int
    let more: () -> Void

    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        Button("Show \(count) more", action: more)
            .buttonStyle(QuietButtonStyle())
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, (narrow ? TaskCard.words : 42) - QuietButtonStyle.inset)
            .padding(.bottom, 8)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

/// The way to today for tasks of another day: "Move to today →".
struct DayMoveButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Text(label)
                Image(systemName: "arrow.right")
                    .font(.icon(11))
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(QuietButtonStyle())
    }
}
