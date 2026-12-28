import SwiftUI

// A goal with a tick a day (`Run`): how it looks on the goal's card, in the open goal, and as it is set up.

/// What a run says on its goal's face.
struct RunFace: Equatable {
    var done: Int
    var count: Int
    var days = Weekdays.every
    /// Today's is still to do; it is done; there is none today (nil).
    var today: Bool?
    /// The day it ends on, and the next one it has, where that isn't today.
    var ends: DayKey?
    var next: DayKey?

    init(done: Int = 0, count: Int, days: Weekdays = .every, today: Bool? = nil, ends: DayKey? = nil, next: DayKey? = nil) {
        self.done = done
        self.count = count
        self.days = days
        self.today = today
        self.ends = ends
        self.next = next
    }

    init(_ run: Run, today: DayKey) {
        self.init(done: run.done.count, count: run.count, days: run.days, today: run.doneOn(today) != nil ? true : run.due(today) != nil ? false : nil,
                  ends: run.ends, next: run.open.first { $0.date > today }?.date)
    }
}

/// Words for the days of a run.
enum RunWords {
    /// "Every day", "On weekdays", "Mon, Wed, Fri", "Every month on the 1st" (`short`: "Every month").
    static func days(_ days: Weekdays, short brief: Bool = false) -> String {
        if days == .every { return tr("Every day") }
        if days == .working { return tr("On weekdays") }
        if let day = days.monthDay { return brief || day == 0 ? tr("Every month") : tr("Every month on the {day}", ["day": nth(day)]) }
        let short = Dates.weekdayNames(.short)
        return (0..<7).filter { days.on(($0 + DayKey.weekStart) % 7) }.map { short[$0] }.joined(separator: ", ")
    }

    /// A day of the month as it is said: "1st", «1-го», "1.", «1-га».
    static func nth(_ n: Int) -> String {
        switch Language.shared.current {
        case .ru: return "\(n)-го"
        case .be: return "\(n)-га"
        case .pl: return "\(n)."
        default:
            let ends = ["th", "st", "nd", "rd"]
            return "\(n)" + (n % 10 < 4 && !(11...13).contains(n % 100) ? ends[n % 10] : "th")
        }
    }

    /// "Day 13 of 30". `short`: at the foot of its card, which says how many there are; where the words are longer, only the day.
    static func day(_ n: Int, of count: Int, short: Bool = false) -> String {
        tr(short ? "Day {n} of {total}|card" : "Day {n} of {total}", ["n": num(n), "total": num(count)])
    }

    /// "Until January 24" (with its year when it is a long way off); `short`: "Until Jan 24".
    static func until(_ day: DayKey, today: DayKey, short: Bool = false) -> String {
        let far = day.days(since: today) > 300
        return tr("Until {date}", ["date": (short ? Dates.short(day) : Dates.dayMonth(day)) + (far ? Dates.otherYear(day, today: today) : "")])
    }
}

// MARK: - All its days at a glance

/// The days of a run as rows of circles, like a sheet on the fridge: ink for a day that is done, a ring for one to come, and
/// today's ring in ink. As large as fits.
struct RunDots: View {
    let run: RunFace
    var ink: Color = .ink
    var ring: Color = .checkRing
    var most: CGFloat = 25
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RunGrid(count: run.count, most: most) {
            ForEach(0..<run.count, id: \.self) { i in
                let done = i < run.done, now = i == run.done && run.today == false
                ZStack {
                    Circle().strokeBorder(now ? ink : ring, lineWidth: now ? 1.8 : 1.2)
                    Circle().fill(ink).scaleEffect(done ? 1 : 0.2).opacity(done ? 1 : 0)
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.35), value: done)
            }
        }
        .accessibilityHidden(true)
    }
}

/// So many circles in rows as even as they come, as large as the room allows (`most` from one to the next).
struct RunGrid: Layout {
    let count: Int
    let most: CGFloat
    /// The circles take this much of their places.
    var fills: CGFloat = 0.72

    private func plan(_ size: CGSize) -> (columns: Int, cell: CGFloat) {
        guard count > 0, size.width > 0 else { return (1, 0) }
        var best = (columns: 1, cell: CGFloat(0))
        for columns in 1...max(1, min(count, 40)) {
            let rows = (count + columns - 1) / columns
            let cell = min(most, size.width / CGFloat(columns), size.height / CGFloat(rows))
            // (Of two as large, the one whose last row is full, then the wider one.)
            let full = count % columns == 0, was = count % best.columns == 0
            if cell > best.cell + 0.5 || (abs(cell - best.cell) <= 0.5 && (full && !was || full == was)) { best = (columns, cell) }
        }
        return best
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let room = CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 250, height: proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? 200)
        let plan = plan(room), rows = (count + plan.columns - 1) / plan.columns
        return CGSize(width: room.width, height: CGFloat(rows) * plan.cell)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = plan(bounds.size), side = plan.cell * fills, gap = (plan.cell - side) / 2
        // (Its first circle stands on the line of the words over it, its last one where that line ends.)
        let step = plan.columns > 1 ? (bounds.width - side) / CGFloat(plan.columns - 1) : 0
        for (i, dot) in subviews.enumerated() {
            let x = bounds.minX + CGFloat(i % plan.columns) * step, y = bounds.minY + CGFloat(i / plan.columns) * plan.cell + gap
            dot.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: side, height: side))
        }
    }
}

/// Today's tick at the foot of a goal's card: a task's own line, box and all.
struct RunToday: View {
    let run: RunFace
    static let height: CGFloat = 46
    @Environment(TodayClock.self) private var clock

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous), done = run.today == true
        HStack(spacing: 10) {
            if let today = run.today {
                CheckCircle(checked: today, size: 20)
                Text(today ? tr("Done today") : tr("Done for today?"))
                    .foregroundStyle(today ? .ink2 : .ink)
            } else {
                Text(tr("Free today")).foregroundStyle(.ink2)
            }
            Spacer(minLength: 8)
            Text(run.today == nil ? run.next.map { Dates.relative($0, today: clock.today) ?? Dates.dayName($0) } ?? "" : RunWords.day(min(run.count, run.done + (done ? 0 : 1)), of: run.count, short: true))
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(.ink3)
                .contentTransition(.numericText())
        }
        .font(.system(size: 15, weight: .medium))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, 13)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background { shape.fill(done || run.today == nil ? Color.canvas : .surface).strokeBorder(.line2, lineWidth: done || run.today == nil ? 0 : 1) }
        .animation(.easeOut(duration: Tokens.Motion.base), value: run)
    }
}

// MARK: - In the open goal

/// Every day of the run as a circle with its number, to be ticked one after another. Of a long one the five weeks about today, and
/// the rest a tap away.
struct RunChart: View {
    let run: Run
    let today: DayKey
    /// The next one is ticked; the one ticked last is opened again.
    let tick: (Bool) -> Void
    @State private var whole = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// As many as are there at once without a word.
    private static let short = 42

    var body: some View {
        let columns = run.count > Self.short ? 7 : 6, shown = shown(columns)
        VStack(alignment: .leading, spacing: 0) {
            if shown.lowerBound > 0 { rest(trn(shown.lowerBound, "{n} day before that", "{n} days before that")) }
            days(shown, columns: columns)
            if shown.upperBound < run.count { rest(trn(run.count - shown.upperBound, "{n} more day", "{n} more days")) }
        }
    }

    private func shown(_ columns: Int) -> Range<Int> {
        guard !whole, run.count > Self.short else { return 0..<run.count }
        let rows = (run.count + columns - 1) / columns, now = min(run.done.count, run.count - 1) / columns
        let first = max(0, min(now - 1, rows - 5))
        return first * columns..<min(run.count, (first + 5) * columns)
    }

    private func rest(_ words: String) -> some View {
        Button { withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { whole = true } } label: {
            Text(words)
                .type(Tokens.Typography.callout)
                .foregroundStyle(.ink3)
                .frame(minHeight: 44)
                .padding(.horizontal, 10)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
    }

    private func days(_ shown: Range<Int>, columns: Int) -> some View {
        let done = run.done.count, ticked = run.doneOn(today) != nil
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: columns), spacing: 0) {
            ForEach(shown, id: \.self) { i in
                let now = i == done && !ticked, back = i == done - 1
                Button { tick(!back) } label: {
                    ZStack {
                        CheckCircle(checked: i < done, size: 40)
                        if i >= done {
                            Circle().strokeBorder(.ink, lineWidth: 2).opacity(now ? 1 : 0)
                            Text(num(i + 1))
                                .font(.system(size: 15, weight: now ? .semibold : .regular))
                                .monospacedDigit()
                                .foregroundStyle(now ? .ink : .ink3)
                        }
                    }
                    .frame(width: 40, height: 40)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .disabled(!(i == done || back))
                .accessibilityLabel(RunWords.day(i + 1, of: run.count))
                .accessibilityValue(i < done ? tr("Done") : now ? tr("Today") : "")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

// MARK: - Setting it up

/// How a goal is reached: a tick every day, or steps, one after another. One switch of two halves, in words alone; the light half is the
/// one it is, and slides over at a tap or under the finger.
struct WayPicker: View {
    /// The days are ticked off.
    let daily: Bool
    let pick: (Bool) -> Void
    @State private var width: CGFloat = 0
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            half(tr("Every day"), on: daily, daily: true)
            half(tr("Step by step"), on: !daily, daily: false)
        }
        .background(alignment: .leading) {
            Capsule()
                .fill(scheme == .dark ? Color.ink.opacity(0.2) : .surface)
                .padding(3)
                .frame(width: width / 2)
                .offset(x: daily ? 0 : width / 2)
                .animation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.18), value: daily)
        }
        .background(.chosen, in: Capsule())
        .contentShape(Capsule())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .simultaneousGesture(DragGesture(minimumDistance: 10).onChanged { now in
            let there = now.location.x < width / 2
            if abs(now.translation.width) > abs(now.translation.height), there != daily { pick(there) }
        })
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }

    private func half(_ name: String, on: Bool, daily: Bool) -> some View {
        Button { pick(daily) } label: {
            Text(name)
                .type(Tokens.Typography.callout, weight: .medium)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(on ? .ink : .ink3)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .animation(.easeOut(duration: Tokens.Motion.base), value: on)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(daily ? "goal.way.daily" : "goal.way.steps")
    }
}

/// How many days, and which of the week. Fewer days of the week make for a later end. A task may go on with no end, or come once a
/// month (`always`): then the large number is the day of the month.
struct RunPicker: View {
    @Binding var count: Int
    @Binding var days: Weekdays
    var always = false
    /// So many are done already: fewer than that make no sense.
    var done = 0
    /// The day it ends on, as it is set now.
    let ends: DayKey
    let today: DayKey
    /// The day it begins on: once a month is on that day of it, until another is picked.
    var from = DayKey.today()
    /// The number is being written; set to true, it begins, and to false, it is done with.
    @Binding var writes: Bool

    private static let usual = [7, 10, 14, 21, 30, 40, 50, 60, 75, 90, 100, 120, 150, 200, 250, 300, 365]

    var body: some View {
        let most = max(done, Run.most(on: days)), month = days.monthDay
        let says = month != nil ? tr("of every month") : count == Run.always ? tr("No end") : "\(trn(count, "day", "days")), \(until)"
        VStack(spacing: 0) {
            ZStack {
                if let month {
                    PickWheel(Binding(get: { month }, set: { days = .monthly($0) }), of: Array(1...31), look: .init(size: 66, step: 124, apart: 26),
                              narrow: .init(size: 62, step: 114, apart: 22), words: RunWords.nth)
                        .accessibilityElement()
                        .accessibilityLabel(tr("Day of the month"))
                        .accessibilityValue(RunWords.nth(month))
                        .accessibilityAdjustableAction { days = .monthly(min(31, max(1, month + ($0 == .increment ? 1 : -1)))) }
                        .accessibilityIdentifier("run.monthDay")
                        .transition(.opacity)
                } else {
                    NumberWheel(count: $count, usual: Self.usual, least: max(1, done), most: most, name: tr("How many days"),
                                says: { $0 == Run.always ? tr("No end") : "\(trn($0, "{n} day", "{n} days")), \(until)" }, always: always, asked: $writes)
                        .transition(.opacity)
                }
            }
            .sensoryFeedback(.selection, trigger: month ?? 0)
            .animation(.easeOut(duration: Tokens.Motion.base), value: month == nil)
            Text(says)
                .type(Tokens.Typography.callout)
                .monospacedDigit()
                .foregroundStyle(.ink3)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                // (What is picked goes along with the finger; what it comes to is another thing at once.)
                .transaction(value: says) { $0.animation = nil }
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity, minHeight: 34)
            WeekStrip(days: $days)
                .padding(.top, 14)
            if always {
                WordCapsule(word: tr("Every month"), on: month != nil) {
                    writes = false
                    if month == nil { (days, count) = (.monthly(from.day), Run.always) } else { days = .every }
                }
                .accessibilityIdentifier("run.monthly")
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity)
        .onChange(of: days, initial: true) { if count > most { count = most } }
    }

    private var until: String {
        let words = RunWords.until(ends, today: today)
        return words.prefix(1).lowercased() + words.dropFirst()
    }
}
