import SwiftUI

// The day's rows other than its tasks: "New task" (with Speak), what else there is for the day, and the quiet lines.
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
                    Text(tr("New task"))
                        .font(.token(Tokens.Typography.callout))
                        .foregroundStyle(.ink2)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: (wide ? 48 : 50) * scale)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(tr("New task"))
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

/// What else there is for the day, in one line under its tasks, each group a word and how many it holds. A tap
/// opens it right under the line, and closes the one that was open.
struct DayGroups: View {
    let groups: [DayEntry.Group]
    let toggle: (DayEntry.Fold) -> Void

    /// Between the tasks and the line.
    static let over: CGFloat = 14
    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        // (A narrow iPhone has them closer together, and where the words are long, without their signs.)
        ViewThatFits(in: .horizontal) {
            line(tight: false)
            line(tight: true)
            line(tight: true, signs: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, narrow ? TaskCard.margin : 0)
        // (On iPhone the place a new task comes in over them has it: `LandingRoom`.)
        .padding(.top, narrow ? 0 : Self.over)
        .padding(.bottom, 4)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    private func line(tight: Bool, signs: Bool = true) -> some View {
        HStack(spacing: tight ? 6 : 8) {
            ForEach(groups) { group in
                WordCapsule(word: group.fold.word, count: group.count, on: group.open, tight: tight) { if signs { GroupSign(fold: group.fold) } } action: { toggle(group.fold) }
                    .accessibilityLabel("\(group.fold.label), \(num(group.count))")
                    .accessibilityValue(group.open ? tr("Expanded") : tr("Collapsed"))
                    .accessibilityIdentifier(group.id)
            }
        }
    }
}

/// While a new task is written, what else there is for the day keeps its place and is out of sight: the task comes in right over
/// it, and with the keyboard gone it is there again.
struct StandsAside: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        content
            .opacity(on ? 0 : 1)
            .animation(.easeOut(duration: on ? Tokens.Motion.fast : Tokens.Motion.base), value: on)
            .allowsHitTesting(!on)
            .accessibilityHidden(on)
    }
}

/// A task's own box as the sign of a group of them: dashed while it is no task yet, open while it is to be done, and the tick
/// alone once it is.
struct GroupSign: View {
    let fold: DayEntry.Fold
    private let size: CGFloat = 13

    var body: some View {
        Group {
            switch fold {
            case .suggested: DashedBox(size: size)
            case .earlier: Circle().strokeBorder(.checkRing, lineWidth: 1.5)
            case .done:
                Checkmark()
                    .stroke(.ink3, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(width: size + 4, height: size + 4)
                    .padding(.horizontal, -2.5)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// What can be done with all of the open group at once, over its rows.
struct DayWhole: View {
    enum Whole {
        /// Everything suggested becomes a task of the day.
        case add(() -> Void)
        /// Every task left open on an earlier day comes along.
        case move(() -> Void)
    }

    let whole: Whole

    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        HStack(spacing: 8) {
            switch whole {
            case .add(let add):
                Text(tr("From your goals and habits"))
                Spacer(minLength: 0)
                Button(tr("Add all"), action: add)
                    .accessibilityIdentifier("offers.addAll")
            case .move(let move):
                Text(tr("Still open"))
                Spacer(minLength: 0)
                DayMoveButton(label: tr("All to today"), action: move)
                    .accessibilityIdentifier("moveToToday")
            }
        }
        .buttonStyle(QuietButtonStyle())
        .font(.token(Tokens.Typography.footnote))
        .foregroundStyle(.ink3)
        .padding(.leading, narrow ? TaskCard.mark : 12)
        .padding(.trailing, (narrow ? TaskCard.mark : 12) - QuietButtonStyle.inset)
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}

/// A past day with tasks still open: one quiet line above the list, its words where the boxes are, with the way to bring
/// them to today.
struct DayLeftOpenNotice: View {
    let count: Int
    let move: () -> Void

    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        let words = Text(trn(count, "{n} left open on this day", "{n} left open on this day"))
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink2)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                words.lineLimit(1)
                DayMoveButton(label: tr("Move to today"), action: move)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 0) {
                words
                DayMoveButton(label: tr("Move to today"), action: move)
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
            .padding(.leading, narrow ? TaskCard.margin : 42)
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
        Button(tr("Show {n} more", ["n": num(count)]), action: more)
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
