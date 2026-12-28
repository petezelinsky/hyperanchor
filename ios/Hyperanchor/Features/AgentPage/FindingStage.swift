import SwiftUI

/// What the agent has noticed, under its words: the thing itself at a glance, and the two answers to its question. What is only offered
/// is drawn in dashes, as everywhere; said yes to, it is there.
struct FindingStage: View {
    let finding: Finding
    /// It was said yes to a moment ago.
    let taken: Bool
    let today: DayKey
    let goal: (String?) -> Goal?
    /// One of several tasks is meant, or not.
    let toggle: (String) -> Void
    let take, leave: () -> Void
    /// The room there is for the picture.
    var height: CGFloat = 156

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                picture
                    .modifier(Comes(up: finding.shows == .tasks))
                    .id(finding.id)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.easeOut(duration: 0.1))))
            }
            .padding(.horizontal, finding.shows == .tasks ? 0 : 20)
            .frame(maxWidth: .infinity, minHeight: height)
            // (The picture says the most: neither of the two is as black as it.)
            HStack(spacing: 6) {
                Button(action: leave) {
                    Text(tr("Not now"))
                        .font(.body.weight(.medium))
                        .foregroundStyle(.ink3)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .contentShape(Capsule())
                }
                .accessibilityIdentifier("agent.notNow")
                Button(action: take) {
                    ZStack {
                        Text(word).id(word)
                            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.08)), removal: .opacity.animation(.easeOut(duration: 0.08))))
                    }
                        .font(.body.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(can ? .ink : .ink3)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                        .background(.chosen, in: Capsule())
                        .contentShape(Capsule())
                }
                .disabled(!can)
                .accessibilityIdentifier("agent.take")
            }
            .buttonStyle(PressableStyle())
            .lineLimit(1)
            // (What is seen of them stands in the middle: the words alone have air on their left.)
            .offset(x: -7)
            .animation(.easeOut(duration: Tokens.Motion.base), value: word)
            .opacity(taken ? 0 : 1)
            .animation(.easeOut(duration: 0.16), value: taken)
            .allowsHitTesting(!taken)
            .padding(.top, 30)
        }
    }

    /// (Of several tasks, as many as are meant.)
    private var word: String { finding.shows == .tasks && finding.starts == nil && finding.does.count > 1 ? AgentReply.word(finding.does, today: today) : finding.act }
    private var can: Bool { finding.does.contains(where: \.on) }

    @ViewBuilder
    private var picture: some View {
        switch finding.shows {
        // (All there is to it is in the words over it.)
        case .climb(let climb): ClimbPicture(climb: climb, taken: taken).frame(maxWidth: 372).frame(height: height).accessibilityElement(children: .ignore).accessibilityHidden(true)
        case .load(let load): LoadPicture(load: load, taken: taken).frame(maxWidth: 372).frame(height: height).accessibilityElement(children: .ignore).accessibilityHidden(true)
        case .weeks(let weeks): WeeksPicture(weeks: weeks, taken: taken).frame(height: height).accessibilityElement(children: .ignore).accessibilityHidden(true)
        case .tasks:
            VStack(spacing: TaskCard.gap) {
                ForEach(finding.does) { offer in
                    if finding.starts != nil {
                        FindingTask(title: offer.title, note: goal(offer.goalId)?.title, size: offer.size, progress: offer.task.flatMap(Parts.progress))
                    } else {
                        ZStack {
                            if taken, offer.on, !offer.goes {
                                FindingTask(title: offer.title, note: goal(offer.goalId)?.title, size: offer.size).transition(.opacity)
                            } else {
                                AgentOfferRow(offer: offer, goal: goal(offer.goalId), today: today) { toggle(offer.id) }.transition(.opacity)
                            }
                        }
                        .opacity(taken && (offer.goes || !offer.on) ? 0 : 1)
                    }
                }
            }
            .padding(.horizontal, TaskCard.margin)
            .frame(maxWidth: 480)
            .animation(Motion.out(Tokens.Motion.base), value: taken)
        }
    }
}

/// What was there before is gone first.
private struct Comes: ViewModifier {
    /// It comes up a little.
    let up: Bool
    @State private var there = false

    func body(content: Content) -> some View {
        content
            .opacity(there ? 1 : 0)
            .offset(y: there || !up ? 0 : 6)
            .animation(.smooth(duration: up ? 0.3 : 0.16).delay(0.12), value: there)
            .onAppear { there = true }
    }
}

/// A task as it stands on Tasks, to be looked at.
private struct FindingTask: View {
    let title: String
    let note: String?
    let size: TaskSize?
    var progress: Double?

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            CheckCircle(checked: false, size: TaskCard.box, progress: progress)
                .frame(width: TaskCard.column, height: TaskCard.line, alignment: .leading)
            TaskLine(title: title, goal: note, whole: true, goalBelow: true)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let size { SizeTag(size: size).frame(height: TaskCard.line).padding(.trailing, 6) }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(minHeight: TaskCard.line)
        .background { TaskCardFace(done: false, picked: false) }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - A number that grows

/// Each time a dot, a little higher than the one before it; and in rings the times to come, up to the number it is to reach. The next
/// of them is the one that is offered.
private struct ClimbPicture: View {
    let climb: Finding.Climb
    let taken: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var there = false

    /// The room over the highest dot for its number, and under the lowest for the days.
    private static let head: CGFloat = 24, foot: CGFloat = 26

    var body: some View {
        let all = climb.was + climb.next, low = all.first ?? 0, high = all.last ?? 1, last = climb.was.count - 1
        GeometryReader { room in
            let slot = room.size.width / CGFloat(max(1, all.count)), dot = min(13, slot * 0.64), plot = room.size.height - Self.head - Self.foot - dot
            let x = { (i: Int) in slot * (CGFloat(i) + 0.5) }
            let y = { (i: Int) in Self.head + dot / 2 + plot * (1 - (all[i] - low) / max(0.001, high - low)) }
            ZStack(alignment: .topLeading) {
                ForEach(all.indices, id: \.self) { i in
                    mark(i - climb.was.count, dot)
                        .scaleEffect(there || reduceMotion ? 1 : 0.2)
                        .opacity(there ? 1 : 0)
                        .animation(reduceMotion ? Motion.reduced : .spring(duration: 0.42, bounce: 0.3).delay(Double(i) * 0.03), value: there)
                        .position(x: x(i), y: y(i))
                }
                // (Taken up, the next one is where they are to be.)
                label(taken ? climb.then : climb.now, at: CGPoint(x: x(taken ? last + 1 : last), y: y(taken ? last + 1 : last) - dot / 2 - 12), after: last)
                    .animation(reduceMotion ? Motion.reduced : .smooth(duration: 0.4), value: taken)
                label(climb.top, at: CGPoint(x: x(all.count - 1), y: y(all.count - 1) - dot / 2 - 12), after: all.count)
                HStack {
                    Text(climb.from)
                    Spacer(minLength: 8)
                    Text(climb.by)
                }
                .type(Tokens.Typography.caption, weight: .medium)
                .foregroundStyle(.ink3)
                .padding(.horizontal, max(0, (slot - dot) / 2))
                .frame(width: room.size.width)
                .offset(y: room.size.height - 16)
                .opacity(there ? 1 : 0)
                .animation(.easeOut(duration: 0.3).delay(0.2), value: there)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onAppear { there = true }
    }

    /// `ahead`: 0 is the next one; before it they are done.
    @ViewBuilder
    private func mark(_ ahead: Int, _ size: CGFloat) -> some View {
        if ahead < 0 {
            Circle().fill(.ink).frame(width: size, height: size)
        } else if ahead > 0 {
            Circle().strokeBorder(.checkRing.opacity(0.7), lineWidth: 1.2).frame(width: size, height: size)
        } else {
            NextRing(size: size, taken: taken)
        }
    }

    private func label(_ text: String, at place: CGPoint, after i: Int) -> some View {
        Text(text)
            .type(Tokens.Typography.footnote, weight: .semibold)
            .monospacedDigit()
            .contentTransition(.numericText())
            .foregroundStyle(.ink)
            .fixedSize()
            .position(place)
            .opacity(there ? 1 : 0)
            .animation(.easeOut(duration: 0.24).delay(Double(i) * 0.03 + 0.08), value: there)
    }
}

/// The one that is offered: a ring of dashes in ink; taken up, it closes.
private struct NextRing: View {
    let size: CGFloat
    let taken: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line: CGFloat = size > 16 ? 1.8 : 1.6, round = .pi * (size - line), n = max(5, (round / 5.4).rounded()), dash = round / n / 2, still = reduceMotion
        ZStack {
            Circle().strokeBorder(.ink, style: StrokeStyle(lineWidth: line, dash: [dash, dash])).opacity(taken ? 0 : 1)
            Circle().inset(by: line / 2).trim(from: 0, to: taken ? 1 : 0).stroke(.ink, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
        .keyframeAnimator(initialValue: 1.0, trigger: taken) { view, scale in
            view.scaleEffect(still ? 1 : scale)
        } keyframes: { _ in
            CubicKeyframe(1.0, duration: 0.2)
            CubicKeyframe(1.35, duration: 0.14)
            SpringKeyframe(1, duration: 0.3, spring: .bouncy)
        }
        .animation(reduceMotion ? Motion.reduced : .easeInOut(duration: 0.32), value: taken)
    }
}

// MARK: - The last weeks

/// Four weeks as a calendar has them: a day it was done is a dot, the others are rings, and the one it is offered for is in dashes. Where
/// it stopped is seen before it is read.
private struct WeeksPicture: View {
    let weeks: Finding.Weeks
    let taken: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var there = false

    var body: some View {
        GeometryReader { room in
            let rows = weeks.days.count / 7, cell = CGSize(width: min(44, room.size.width / 7), height: (room.size.height - 22) / CGFloat(max(1, rows))), dot = min(24, cell.height - 9)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(Array(Dates.weekdayNames(.least).enumerated()), id: \.offset) { i, name in
                        Text(name)
                            .type(Tokens.Typography.caption2, weight: i == weeks.today % 7 ? .semibold : .medium)
                            .foregroundStyle(i == weeks.today % 7 ? .ink : .ink3)
                            .frame(width: cell.width)
                    }
                }
                .frame(height: 22, alignment: .top)
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            let i = row * 7 + column
                            mark(weeks.days[i], dot)
                                .frame(width: cell.width, height: cell.height)
                                .scaleEffect(there || reduceMotion ? 1 : 0.3)
                                .opacity(there ? 1 : 0)
                                .animation(reduceMotion ? Motion.reduced : .spring(duration: 0.4, bounce: 0.28).delay(Double(row) * 0.09 + Double(column) * 0.018), value: there)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onAppear { there = true }
    }

    @ViewBuilder
    private func mark(_ day: Finding.Weeks.Day, _ size: CGFloat) -> some View {
        switch day {
        case .done: Circle().fill(.ink).frame(width: size, height: size)
        case .none: Circle().strokeBorder(.checkRing.opacity(0.55), lineWidth: 1.2).frame(width: size, height: size)
        case .ahead: Circle().strokeBorder(.checkRing.opacity(0.28), lineWidth: 1.2).frame(width: size, height: size)
        case .soon: NextRing(size: size, taken: taken)
        }
    }
}

// MARK: - Days side by side

/// Days as Analytics draws them, each as high as it has tasks. Those that would go stand out in ink on the day that has too many, and where
/// they would come to there is room for them in dashes. Said yes to, they are there.
private struct LoadPicture: View {
    let load: Finding.Load
    let taken: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var there = false

    private static let head: CGFloat = 22, foot: CGFloat = 24

    private struct Block: Identifiable {
        let id: Int
        /// The columns, and how high it stands in each.
        let from: Int, low: Int, to: Int, high: Int
    }

    private var blocks: [Block] {
        var went: [Int: Int] = [:], came: [Int: Int] = [:]
        return load.moves.enumerated().map { i, move in
            defer { (went[move.from], came[move.to]) = ((went[move.from] ?? 0) + 1, (came[move.to] ?? 0) + 1) }
            return Block(id: i, from: move.from, low: load.columns[move.from].drawn + (went[move.from] ?? 0), to: move.to, high: load.columns[move.to].drawn + (came[move.to] ?? 0))
        }
    }

    var body: some View {
        let blocks = blocks, columns = load.columns
        let goes = columns.indices.map { i in blocks.count { $0.from == i } }, comes = columns.indices.map { i in blocks.count { $0.to == i } }
        /// How many there are, and how high that is drawn.
        let count = columns.indices.map { i in columns[i].stays + (taken ? comes[i] : goes[i]) }, high = columns.indices.map { i in columns[i].drawn + max(taken ? 0 : goes[i], comes[i]) }
        GeometryReader { room in
            let slot = room.size.width / CGFloat(max(1, columns.count)), wide = min(36, slot * 0.6), plot = room.size.height - Self.head - Self.foot
            let unit = min(17, plot / CGFloat(max(columns.indices.map { columns[$0].drawn + max(goes[$0], comes[$0]) }.max() ?? 1, 5))), base = Self.head + plot
            let x = { (i: Int) in slot * (CGFloat(i) + 0.5) }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.line2).frame(width: room.size.width, height: 1).offset(y: base)
                ForEach(columns.indices, id: \.self) { i in
                    let wave = reduceMotion ? Motion.reduced : Motion.out(Tokens.Motion.data).delay(Double(i) * 0.05)
                    // (What has come to a day is a part of it, once it is there.)
                    let tall = there || reduceMotion ? CGFloat(columns[i].drawn + (taken ? comes[i] : 0)) * unit : 0
                    // What stays there, one shape.
                    let shape = UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7, style: .continuous)
                    shape.fill(.press).strokeBorder(.line2, lineWidth: 1)
                        .frame(width: wide, height: max(0, tall))
                        .opacity(columns[i].stays + (taken ? comes[i] : 0) > 0 ? 1 : 0)
                        .animation(wave, value: there)
                        .animation(reduceMotion ? Motion.reduced : .easeOut(duration: 0.2).delay(0.52 + Double(blocks.last { $0.to == i }?.id ?? 0) * 0.08), value: taken)
                        .position(x: x(i), y: base - tall / 2)
                    Text(num(count[i]))
                        .type(Tokens.Typography.footnote, weight: .semibold)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(count[i])))
                        .foregroundStyle(goes[i] > 0 ? .ink : .ink3)
                        .opacity(there && count[i] > 0 ? 1 : 0)
                        .position(x: x(i), y: base - CGFloat(high[i]) * unit - 11)
                        .animation(reduceMotion ? Motion.reduced : .smooth(duration: 0.4).delay(taken ? 0.24 : 0.3 + Double(i) * 0.03), value: there)
                        .animation(reduceMotion ? Motion.reduced : .smooth(duration: 0.4).delay(0.24), value: taken)
                    Text(columns[i].name)
                        .type(Tokens.Typography.caption, weight: columns[i].today ? .semibold : .medium)
                        .foregroundStyle(columns[i].today ? .ink : .ink3)
                        .fixedSize()
                        .position(x: x(i), y: base + 15)
                }
                ForEach(blocks) { block in
                    let tile = RoundedRectangle(cornerRadius: min(5, unit * 0.36), style: .continuous), size = CGSize(width: wide, height: unit - 2.5)
                    let at = { (column: Int, level: Int) in CGPoint(x: x(column), y: base - (CGFloat(level) + 0.5) * unit) }
                    tile.strokeBorder(.ink3, style: StrokeStyle(lineWidth: 1.2, dash: [3, 3]))
                        .frame(width: size.width, height: size.height)
                        .position(at(block.to, block.high))
                        .opacity(there && !taken ? 1 : 0)
                        .animation(.easeOut(duration: 0.24).delay(taken ? 0.3 + Double(block.id) * 0.08 : 0.55 + Double(block.id) * 0.07), value: there)
                        .animation(.easeOut(duration: 0.16).delay(0.3 + Double(block.id) * 0.08), value: taken)
                    tile.fill(.ink)
                        .opacity(taken ? 0 : 1)
                        .animation(.easeOut(duration: 0.26).delay(0.5 + Double(block.id) * 0.08), value: taken)
                        .frame(width: size.width, height: size.height)
                    .modifier(Flight(at: taken ? 1 : 0, from: at(block.from, block.low), to: at(block.to, block.high), over: 34))
                    .animation(reduceMotion ? Motion.reduced : .timingCurve(0.45, 0, 0.2, 1, duration: 0.5).delay(Double(block.id) * 0.08), value: taken)
                    .opacity(there ? 1 : 0)
                    .scaleEffect(there || reduceMotion ? 1 : 0.6, anchor: UnitPoint(x: x(block.from) / max(1, room.size.width), y: at(block.from, block.low).y / max(1, room.size.height)))
                    .animation(reduceMotion ? Motion.reduced : .spring(duration: 0.42, bounce: 0.3).delay(0.3 + Double(block.id) * 0.07), value: there)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onAppear { there = true }
    }

    /// From one place to another in a low arc.
    private struct Flight: ViewModifier, Animatable {
        nonisolated var at: CGFloat
        let from: CGPoint, to: CGPoint
        let over: CGFloat

        nonisolated var animatableData: CGFloat {
            get { at }
            set { at = newValue }
        }

        func body(content: Content) -> some View {
            let top = min(from.y, to.y) - over, k = 1 - at
            // (A curve through a point over the higher of the two.)
            let x = from.x + (to.x - from.x) * at, y = k * k * from.y + 2 * k * at * (2 * top - (from.y + to.y) / 2) + at * at * to.y
            content.position(x: x, y: at == 0 ? from.y : at == 1 ? to.y : y)
        }
    }
}
