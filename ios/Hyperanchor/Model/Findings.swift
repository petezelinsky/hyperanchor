import Foundation

/// Something the agent has noticed by itself, and the one thing it would do about it. It is worked out on the phone, from the person's
/// own tasks and goals, as the page is looked at: nothing is asked for, nothing is waited for, and nothing is sent anywhere.
struct Finding: Identifiable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case climbs, full, stopped, quiet, left, old, waits, free, first }

    let kind: Kind
    /// What it is about: a goal, a task, a day. With the kind, it is the same one the next time.
    let about: String
    /// What it sees; and what it would do, a question that two buttons answer.
    private(set) var says: String
    private(set) var asks: String
    /// The button that says yes, and what is said once it is done.
    let act: String
    var done = ""
    let shows: Shows
    /// What would be done to the tasks.
    var does: [AgentOffer] = []
    /// The task Focus begins with.
    var starts: String?
    /// The more, the sooner it is said.
    var weight = 0.0

    var id: String { "\(kind.rawValue):\(about)" }

    /// Its words, set as they are drawn.
    fileprivate var set: Finding {
        var finding = self
        (finding.says, finding.asks) = (Findings.set(says), Findings.set(asks))
        return finding
    }

    /// How it is seen at a glance.
    enum Shows: Equatable, Sendable {
        case climb(Climb), load(Load), weeks(Weeks), tasks
    }

    /// A number that grows from one time to the next: each time a dot, a little higher, and in rings the times to come, up to where it is
    /// to get.
    struct Climb: Equatable, Sendable {
        var was: [Double], next: [Double]
        /// The number it is at, the next one, and the one it is to reach, as they are written.
        var now: String, then: String, top: String
        /// The day of the first dot, and of the last ring.
        var from: String, by: String
    }

    /// Days side by side, each as high as it has tasks; what goes from one, and where to.
    struct Load: Equatable, Sendable {
        struct Column: Equatable, Sendable, Identifiable {
            /// The day's; 0: those gone by.
            var id: Int
            var name: String
            var today = false
            var stays: Int
            /// As many of them as are drawn: a heap of old ones would dwarf the days.
            var drawn: Int
        }

        struct Move: Equatable, Sendable { var from: Int, to: Int }

        var columns: [Column]
        /// By the columns' places.
        var moves: [Move]
    }

    /// The last weeks as a calendar has them, a dot a day.
    struct Weeks: Equatable, Sendable {
        enum Day: Equatable, Sendable { case none, done, soon, ahead }

        var start: DayKey
        var days: [Day]
        var today: Int
    }
}

/// What there is to notice, the most pressing first.
struct Findings: Sendable {
    let today: DayKey
    let hour: Int
    /// All that is known: what was, and what is planned.
    let tasks: [TaskItem]
    /// The goals still ahead, and the steps on offer for them.
    let goals: [Goal]
    var steps: [GoalStep] = []
    /// Not to be spoken of for now; and what was answered today already, whatever was said of it (`Finding.about`).
    var hushed: Set<String> = []
    var answered: Set<String> = []

    /// The most that is said in one go: it is a word or two, not a report.
    static let most = 5

    fileprivate var evening: Bool { hour >= AgentLimits.evening }

    /// `only`: that kind and no other (pictures of it).
    func all(only: Finding.Kind? = nil) -> [Finding] {
        let book = Book(self)
        // (A goal is spoken of once: of its number that grows, of a step that has stopped, or of its silence.)
        let climbs = book.climbs()
        var told = Set(climbs.map(\.about))
        let stopped = (goals.filter { !told.contains($0.id) && book.run(of: $0) == nil }.compactMap { book.stopped($0) } + [book.stoppedAlone()].compactMap(\.self))
            .sorted { $0.weight > $1.weight }.prefix(2)
        told.formUnion(stopped.map(\.about))
        let quiet = goals.filter { !told.contains($0.id) }.compactMap { book.quiet($0) }.sorted { $0.weight > $1.weight }.prefix(1)
        let found = climbs + stopped + quiet + [book.full(), book.behind(), book.old(), book.waits(), book.free(), book.first()].compactMap(\.self)
        if let only { return found.filter { $0.kind == only }.map(\.set) }
        return Array(found.filter { !hushed.contains($0.id) && !answered.contains($0.about) }.sorted { ($0.weight, $1.id) > ($1.weight, $0.id) }.prefix(Self.most)).map(\.set)
    }

    /// A few words that stay on one line.
    static func whole(_ words: String) -> String { words.replacingOccurrences(of: " ", with: "\u{00A0}") }

    /// Set large, a number stays with the word after it.
    fileprivate static func set(_ words: String) -> String { words.replacingOccurrences(of: #"(\d) (?=\p{L})"#, with: "$1\u{00A0}", options: .regularExpression) }

    /// A title inside a sentence: a long one is cut at a word.
    static func quoted(_ title: String, _ max: Int = 34) -> String {
        let line = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > max else { return inner(line) }
        var cut = String(line.prefix(max))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > max / 2 { cut = String(cut[..<space]) }
        while let last = cut.last, last.isPunctuation || last.isWhitespace { cut.removeLast() }
        return inner(cut, more: "…")
    }

    /// Quotation marks of its own, as they are set inside those around it.
    private static func inner(_ title: String, more: String = "") -> String {
        guard title.contains(where: { "«»“”„\"".contains($0) }) else { return title + more }
        let marks: [Character] = switch Language.shared.current {
        case .en: ["‘", "’"]
        case .ru, .be: ["„", "“"]
        case .pl: ["«", "»"]
        }
        var out = "", inside = false
        for sign in title {
            guard "«»“”„\"".contains(sign) else {
                out.append(sign)
                continue
            }
            out.append(marks[inside ? 1 : 0])
            inside.toggle()
        }
        return out + more + (inside ? String(marks[1]) : "")
    }
}

// MARK: - The person's tasks, read for it

/// The tasks as the findings read them, sorted once.
private struct Book {
    let it: Findings
    /// Done, the oldest first; days of a run aside.
    let done: [TaskItem]
    /// Still to do from today on, and left open before it.
    let ahead: [TaskItem]
    let left: [TaskItem]
    /// How many tasks they do on a day that has any; nil: too few days to tell.
    let usual: Int?
    /// How many tasks a day has in all, what is ticked every day among them.
    private let count: [DayKey: Int]
    /// What is done, or to do, for each goal: the tasks tied to it, and those that are plainly about the same.
    private let forGoal: [String: [TaskItem]]
    private let stems: [String: Set<String>]

    private var today: DayKey { it.today }
    private var tomorrow: DayKey { it.today.adding(days: 1) }

    init(_ it: Findings) {
        self.it = it
        let own = it.tasks.filter { Run.Mark($0.id) == nil }.sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }
        done = own.filter(\.done)
        ahead = own.filter { !$0.done && $0.date >= it.today }
        left = own.filter { !$0.done && $0.date < it.today }
        count = Dictionary(grouping: it.tasks.filter { $0.done || $0.date >= it.today }, by: \.date).mapValues(\.count)

        let month = it.today.adding(days: -35), per = Dictionary(grouping: it.tasks.filter { $0.done && $0.date >= month && $0.date < it.today }, by: \.date).values.map(\.count).sorted()
        usual = per.count < 5 ? nil : per[per.count / 2]

        // (Only what is lately, or to come: years of tasks say nothing of now.)
        let lately = own.filter { $0.date >= it.today.adding(days: -150) }
        let stems = Dictionary(lately.map { ($0.id, Set(Words.stems($0.title))) }) { a, _ in a }
        let open = Set(it.goals.map(\.id))
        var steps = Dictionary(grouping: lately.filter { $0.goalId.map(open.contains) == true }) { $0.goalId! }
        // The words a goal's steps keep using: a task with no goal that has two of them, or says just what one of them does, is one of its
        // steps too, tied to it or not.
        let words = steps.mapValues { tasks -> Set<String> in
            var count: [String: Int] = [:]
            for task in tasks { for stem in stems[task.id] ?? [] { count[stem, default: 0] += 1 } }
            return Set(count.filter { $0.value >= 2 }.keys)
        }
        let said = steps.mapValues { Set($0.map { Suggest.habitKey($0.title) }) }
        for task in lately where task.goalId == nil {
            let own = stems[task.id] ?? [], key = Suggest.habitKey(task.title)
            let shares = steps.keys.map { goal in (goal: goal, count: said[goal]!.contains(key) ? 10 : words[goal]!.intersection(own).count) }.filter { $0.count > 1 }
                .sorted { ($0.count, $1.goal) > ($1.count, $0.goal) }
            guard let best = shares.first, shares.dropFirst().first?.count != best.count else { continue }
            steps[best.goal]?.append(task)
        }
        forGoal = steps.mapValues { $0.sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) } }
        self.stems = stems
    }

    private func open(on day: DayKey) -> [TaskItem] { TaskSorting.inOrder(ahead.filter { $0.date == day }) }
    private func has(on day: DayKey) -> Int { count[day] ?? 0 }
    /// The goal is ticked off day by day.
    func run(of goal: Goal) -> Run? { Run.current(of: it.tasks.filter { $0.goalId == goal.id }) }

    // MARK: Days

    /// The days with the least on them, the nearest first, and one task more on each that is taken.
    private func quietDays(_ count: Int, from day: DayKey, among: Int, below: Int = .max) -> [DayKey] {
        let days = (0..<among).map { day.adding(days: $0) }
        var load = Dictionary(uniqueKeysWithValues: days.map { ($0, has(on: $0)) })
        return (0..<count).compactMap { _ in
            guard let next = days.filter({ load[$0]! < below }).min(by: { (load[$0]!, $0) < (load[$1]!, $1) }) else { return nil }
            load[next]! += 1
            return next
        }
    }

    /// "to Tuesday", "to quieter days".
    private func dayTo(_ day: DayKey) -> String { Dates.dayFor(day, today: today) }

    /// The week from `day` on, as it is, and what goes where in it. `before`: a column of its own for the days gone by.
    private func load(from day: DayKey, moving: [(task: TaskItem, to: DayKey)], before: Bool = false) -> Finding.Load {
        let days = (0..<(before ? 6 : 7)).map { day.adding(days: $0) }, going = Set(moving.map(\.task.id))
        var columns = days.map { day in
            let stays = has(on: day) - moving.count { $0.task.date == day && $0.task.date >= today }
            return Finding.Load.Column(id: day.ordinal, name: day == today ? tr("Today") : Dates.dayShort(day), today: day == today, stays: stays, drawn: stays)
        }
        if before {
            let stays = left.count { !going.contains($0.id) }
            columns.insert(.init(id: 0, name: tr("Earlier"), stays: stays, drawn: min(stays, 3)), at: 0)
        }
        let place = Dictionary(uniqueKeysWithValues: columns.enumerated().map { ($0.element.id, $0.offset) })
        return .init(columns: columns, moves: moving.compactMap { one in
            guard let from = place[one.task.date < today ? 0 : one.task.date.ordinal], let to = place[one.to.ordinal] else { return nil }
            return .init(from: from, to: to)
        })
    }

    private func moved(_ task: TaskItem, _ day: DayKey) -> AgentOffer {
        var offer = AgentOffer(task)
        offer.day = day
        return offer
    }

    private func new(_ title: String, on day: DayKey, size: TaskSize?, goal: String?, step: String? = nil) -> AgentOffer {
        AgentOffer(.init(title: title, date: day, size: size, goalId: goal), stepId: step)
    }

    // MARK: Too much on one day

    /// A day that has far more than they do on one: the most of it that can wait goes to the quieter days after it.
    func full() -> Finding? {
        guard let usual, usual > 0 else { return nil }
        let most = max(usual + 3, (usual * 3 + 1) / 2)
        for day in ((it.hour < 16 ? 0 : 1)..<7).map({ today.adding(days: $0) }) {
            let open = open(on: day), all = has(on: day)
            guard all >= most, open.count > 3 else { continue }
            // (What has its hour stays, and so does what is under way.)
            let free = open.enumerated().filter { one in TaskTime.of(one.element) == nil && one.element.parts?.contains(where: \.done) != true }
            let can: [TaskItem] = free.sorted { (weight($0.element), $0.offset) > (weight($1.element), $1.offset) }.map(\.element)
            let days = quietDays(min(3, all - usual, can.count), from: day.adding(days: 1), among: 6, below: max(usual, 2)).sorted()
            guard !days.isEmpty else { continue }
            let moving = Array(zip(can, days)).map { (task: $0, to: $1) }, first = Findings.quoted(moving[0].task.title)
            let near = Dates.relative(day, today: today)
            let asks = moving.count == 1 ? tr("Move “{title}” to {day}?", ["title": first, "day": dayTo(moving[0].to)])
                : trn(moving.count - 1, "Move “{title}” and {n} more?", "Move “{title}” and {n} more?", ["title": first])
            return Finding(kind: .full, about: day.description, says: near.map { tr("{day} is too full|near", ["day": $0]) } ?? tr("{day} is too full", ["day": Dates.dayTo(day)]),
                           asks: asks, act: moving.count > 1 ? tr("Move {n}", ["n": num(moving.count)]) : tr("Move|offers"),
                           done: trn(moving.count, "{n} task moved", "{n} tasks moved"), shows: .load(load(from: day.adding(days: day == today ? 0 : -1), moving: moving)),
                           does: moving.map { moved($0.task, $0.to) }, weight: day == today ? 92 : 78)
        }
        return nil
    }

    private func weight(_ task: TaskItem) -> Int { (task.size?.rawValue ?? 2) * 2 + (task.goalId == nil ? 1 : 0) }

    // MARK: What was left behind

    /// Each thing once, the latest first, and not what is planned again, or done since.
    private var waiting: [TaskItem] {
        var seen = Set((ahead + done).filter { $0.date >= today.adding(days: -14) }.map { Suggest.habitKey($0.title) })
        return left.sorted { ($0.date, $0.createdAt) > ($1.date, $1.createdAt) }.filter { seen.insert(Suggest.habitKey($0.title)).inserted }
    }

    private static let long = 30

    func behind() -> Finding? {
        let all = waiting.filter { $0.date >= today.adding(days: -Self.long) }
        guard all.count > 1 else { return nil }
        // (As many as Tasks says there are.)
        let count = left.count
        let from = it.hour < 15 && has(on: today) < max(usual ?? 4, 3) ? today : tomorrow
        let going = Array(all.prefix(4)), days = quietDays(going.count, from: from, among: 5).sorted()
        let moving = Array(zip(going, days)).map { (task: $0, to: $1) }
        return Finding(kind: .left, about: "days", says: trn(count, "{n} task is left from earlier days", "{n} tasks are left from earlier days"),
                       asks: count == going.count ? tr("Put them on quiet days?") : trn(going.count, "Put {n} on quiet days?", "Put {n} on quiet days?"),
                       act: tr("Bring back {n}", ["n": num(moving.count)]), done: trn(moving.count, "{n} task is back", "{n} tasks are back"),
                       shows: .load(load(from: today, moving: moving, before: true)), does: moving.map { moved($0.task, $0.to) }, weight: 74)
    }

    /// What nobody has come back to for a month.
    func old() -> Finding? {
        let all = Array(left.filter { $0.date < today.adding(days: -Self.long) }.suffix(3))
        guard !all.isEmpty else { return nil }
        return Finding(kind: .old, about: "days", says: trn(all.count, "{n} task has been open for over a month", "{n} tasks have been open for over a month"),
                       asks: trn(all.count, "Let it go?", "Let them go?"), act: tr("Let go"), done: trn(all.count, "{n} task taken off", "{n} tasks taken off"), shows: .tasks,
                       does: all.map { task in
                           var offer = AgentOffer(task)
                           offer.goes = true
                           return offer
                       }, weight: 48)
    }

    /// Something small that has been put off for long: it is done sooner than it is moved again.
    func waits() -> Finding? {
        let open = waiting.filter { ($0.size ?? .m).rawValue <= TaskSize.m.rawValue && TaskTime.of($0) == nil && (7...Self.long).contains(today.days(since: $0.date)) }
        guard let task = open.min(by: { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }) else { return nil }
        let days = today.days(since: task.date)
        let asks = switch task.size {
        case .xs: tr("It takes a minute. Do it now?")
        case .s: tr("It takes half an hour at most. Do it now?")
        default: tr("Give it ten minutes now?")
        }
        return Finding(kind: .waits, about: task.id, says: trn(days, "“{title}” has waited {n} day", "“{title}” has waited {n} days", ["title": Findings.quoted(task.title)]),
                       asks: asks, act: tr("Start|goal"), shows: .tasks, does: [AgentOffer(task)], starts: task.id, weight: it.hour < 20 ? 70 : 30)
    }

    // MARK: A number that grows

    /// What is done again and again with a number that grows, on the way to the one its goal has: when it gets there at this pace, and the
    /// next one of it.
    func climbs() -> [Finding] {
        it.goals.compactMap { goal -> Finding? in
            guard let path = path(goal) else { return nil }
            let gap = max(1, Double(path.days.last!.days(since: path.days.first!)) / Double(path.values.count - 1))
            let since = Double(today.days(since: path.days.last!))
            // (Planned already, or let go of.)
            guard since <= max(10, gap * 3), !ahead.contains(where: { task in (Words.numbers(task.title).first?.value ?? 0) > path.values.last! && !(stems[task.id] ?? []).isDisjoint(with: path.stems) }) else { return nil }
            let on = since < 1 || it.hour >= 20 ? tomorrow : gap > 5 && since < gap - 1 ? path.days.last!.adding(days: Int(gap.rounded())) : today
            guard let next = path.next else { return nil }
            let perOne = Double(path.days.last!.days(since: path.days.first!)) / (path.values.last! - path.values.first!)
            let by = on.adding(days: Int(((path.target - next.value) * perOne).rounded(.up)))
            let times = max(1, Int(((path.target - path.values.last!) / (next.value - path.values.last!)).rounded(.up)))
            // (So many that they are still told apart.)
            let shown = min(times, 8), rings = (0..<shown).map { shown == 1 ? path.target : next.value + (path.target - next.value) * Double($0) / Double(shown - 1) }
            let was = path.values.suffix(max(8, 16 - shown))
            let early = goal.due.map { $0.days(since: by) } ?? 0
            let lead = early >= 3 ? trn(early, "{n} day early.", "{n} days early.") + "\n"
                : early <= -3 ? trn(-early, "{n} day late.", "{n} days late.") + "\n" : ""
            let does = on == today ? tr("Do {number} today?", ["number": next.written]) : on == tomorrow ? tr("Do {number} tomorrow?", ["number": next.written])
                : tr("Do {number} on {day}?", ["number": next.written, "day": Dates.dayTo(on)])
            // (One more, and that is it.)
            let says = next.value >= path.target ? tr("Next time you reach {number}", ["number": path.top])
                : tr("At this pace you reach {number} by {date}", ["number": path.top, "date": Findings.whole(Dates.dayMonth(by))])
            return Finding(kind: .climbs, about: goal.id, says: says,
                           asks: lead + Findings.whole(does), act: tr("Add it"), done: added(on),
                           shows: .climb(.init(was: Array(was), next: rings, now: path.now, then: next.written, top: path.top, from: Dates.short(path.days[path.days.count - was.count]), by: Dates.short(by))),
                           does: [new(next.title, on: on, size: path.last.size, goal: goal.id)], weight: 90 - Double(on.days(since: today)))
        }
    }

    private func added(_ day: DayKey) -> String { day == today ? tr("Added to today") : tr("Added for {day}", ["day": dayTo(day)]) }

    private struct Path {
        var values: [Double], days: [DayKey]
        /// The task it was the last time, and the words such tasks share.
        var last: TaskItem, stems: Set<String>
        /// All of them.
        var ids: Set<String>
        var target: Double
        var now: String, top: String
        var next: (title: String, value: Double, written: String)?
    }

    private func path(_ goal: Goal) -> Path? {
        let aims = Words.numbers(goal.title)
        guard !aims.isEmpty else { return nil }
        let counted = (forGoal[goal.id] ?? []).filter(\.done).compactMap { task in
            let numbers = Words.numbers(task.title)
            return numbers.isEmpty ? nil : (task: task, numbers: numbers)
        }
        guard counted.count > 3 else { return nil }
        // The longest way up among those with a word in common.
        var best: [Int] = [], word = ""
        for stem in Set(counted.flatMap { stems[$0.task.id] ?? [] }).sorted() {
            let own = counted.indices.filter { stems[counted[$0].task.id]?.contains(stem) == true }
            guard own.count > best.count else { continue }
            let up = Self.up(own.map { (counted[$0].numbers[0].value, counted[$0].task.date.ordinal) }).map { own[$0] }
            if up.count > best.count { (best, word) = (up, stem) }
        }
        guard best.count > 3 else { return nil }
        let value = { (i: Int) in counted[i].numbers[0].value }
        // ("Journal 28.12": that is the day it was done on.)
        guard !best.allSatisfy({ abs(value($0).rounded(.down) - Double(counted[$0].task.date.day)) <= 1 }) else { return nil }
        let steps = zip(best.dropFirst(), best).map { value($0) - value($1) }.sorted(), step = steps[steps.count / 2]
        // It goes on under other words, too: "Push-ups: 40", and then "Sport: 41, 14, 31".
        for i in counted.indices where counted[i].task.date > counted[best.last!].task.date {
            let by = value(i) - value(best.last!)
            if by > 0, by <= step * 2 { best.append(i) }
        }
        let last = counted[best.last!], at = value(best.last!)
        guard let aim = aims.filter({ $0.value > at }).min(by: { $0.value < $1.value }), aim.value <= at * 20 else { return nil }
        var path = Path(values: best.map(value), days: best.map { counted[$0].task.date }, last: last.task, stems: (stems[last.task.id] ?? []).union([word]), ids: Set(best.map { counted[$0].task.id }), target: aim.value,
                        now: last.numbers[0].written, top: aim.written)
        // Its next time: all the numbers in it go on as they did the last time there were as many.
        let before = best.dropLast().last { counted[$0].numbers.count == last.numbers.count }.map { counted[$0].numbers }
        var title = last.task.title, first: (Double, String)?
        for (k, number) in last.numbers.enumerated().reversed() {
            let grew = before.map { number.value - $0[k].value } ?? 0
            let by = k == 0 ? (grew > 0 && grew <= step * 2 ? grew : step) : grew > 0 && grew <= max(step * 3, number.value * 0.25) ? grew : 0
            guard by > 0 else { continue }
            let next = k == 0 ? min(number.value + by, aim.value) : number.value + by, written = number.like(next)
            title.replaceSubrange(number.range, with: written)
            if k == 0 { first = (next, written) }
        }
        path.next = first.map { (title, $0.0, $0.1) }
        return path
    }

    /// The longest run of growing numbers, each on a day after the one before it, by their places.
    private static func up(_ all: [(value: Double, day: Int)]) -> [Int] {
        guard !all.isEmpty else { return [] }
        var length = Array(repeating: 1, count: all.count), from = Array(repeating: -1, count: all.count)
        for i in all.indices {
            for j in 0..<i where all[j].value < all[i].value && all[i].value <= all[j].value * 2.2 + 3 && all[j].day < all[i].day && all[i].day - all[j].day <= 45 && length[j] + 1 >= length[i] {
                (length[i], from[i]) = (length[j] + 1, j)
            }
        }
        var i = all.indices.max { (length[$0], $0) < (length[$1], $1) }!, out: [Int] = []
        while i >= 0 {
            out.append(i)
            i = from[i]
        }
        return out.reversed()
    }

    // MARK: What has stopped

    /// What stopped longer ago than this was let go of. (And the four weeks that are shown still have some of it.)
    private static let lately = 20

    /// A kind of step they took for a goal again and again, and then no more.
    func stopped(_ goal: Goal) -> Finding? {
        let all = (forGoal[goal.id] ?? []).filter { $0.done && $0.date >= today.adding(days: -60) }
        // (What goes on under other words, its number growing, hasn't stopped.)
        let grows = path(goal)?.ids ?? []
        guard let kind = kinds(of: all).filter({ $0.since >= max(5, 2 * $0.gap + 2) && $0.since <= Self.lately && $0.ids.isDisjoint(with: grows) }).max(by: { $0.days.count < $1.days.count }),
              !ahead.contains(where: { $0.goalId == goal.id && alike($0, kind.last) }) else { return nil }
        return stopped(kind, about: goal.id, goal: goal)
    }

    /// The same of what belongs to no goal: a call on Sundays, a run every other day.
    func stoppedAlone() -> Finding? {
        let free = done.filter { $0.date >= today.adding(days: -75) }
        let taken = Set(forGoal.values.flatMap { $0.map(\.id) })
        let kinds = Dictionary(grouping: free.filter { !taken.contains($0.id) }) { Suggest.habitKey($0.title) }.compactMap { key, own -> KindOfStep? in
            guard key.count > 2, let kind = KindOfStep(key, own, today: today), kind.days.count > 3, kind.gap <= 10, kind.even else { return nil }
            return kind.since >= 2 * kind.gap + 2 && kind.since >= 6 && kind.since <= Self.lately && !ahead.contains { Suggest.habitKey($0.title) == key } ? kind : nil
        }
        // (The more it was their own, and the longer it is overdue.)
        func misses(_ kind: KindOfStep) -> Double { min(4, Double(kind.since) / Double(kind.gap)) * Double(kind.days.count).squareRoot() }
        return kinds.max { (misses($0), $1.key) < (misses($1), $0.key) }.flatMap { stopped($0, about: $0.key, goal: nil) }
    }

    private func alike(_ a: TaskItem, _ b: TaskItem) -> Bool {
        let one = stems[a.id] ?? [], other = stems[b.id] ?? []
        return !one.isEmpty && one.intersection(other).count * 2 >= one.union(other).count
    }

    private func stopped(_ kind: KindOfStep, about: String, goal: Goal?) -> Finding? {
        // (What had a day of the week of its own comes on that day again.)
        let own = kind.weekday.flatMap { day in (0..<7).map { today.adding(days: $0) }.first { $0.dayOfWeek == day } }
        let title = kind.words, on = own ?? (it.hour < 15 && has(on: today) < (usual ?? 4) ? today : tomorrow), left = goal?.due.map { $0.days(since: today) }
        // (What belongs to no goal needs no reason: the weeks it was done in are there to be seen.)
        let why = if let left, left > 0 { trn(left, "{n} day to the goal.", "{n} days to the goal.") + "\n" } else { "" }
        let weeks = weeks(to: on, done: Set(kind.days))
        return Finding(kind: .stopped, about: about, says: trn(kind.since, "{n} day since “{title}”", "{n} days since “{title}”", ["title": Findings.quoted(title)]),
                       asks: why + Findings.whole(on == today ? tr("Once more today?") : on == tomorrow ? tr("Once more tomorrow?") : tr("Once more on {day}?", ["day": dayTo(on)])), act: tr("Add it"), done: added(on),
                       shows: .weeks(weeks),
                       does: [new(title, on: on, size: kind.last.size, goal: goal?.id ?? kind.last.goalId)],
                       weight: (goal == nil ? 75 : 80) + (left.map { $0 < 45 ? 4 : 0 } ?? 0) + min(3, Double(kind.days.count) / 4))
    }

    /// The weeks up to the one it would be in again: four, or as many more as it takes to see how it went before.
    private func weeks(to on: DayKey, done: Set<DayKey>) -> Finding.Weeks {
        let last = on.startOfWeek, count = (4...6).first { n in done.count { $0 >= last.adding(days: -7 * (n - 1)) } > 2 } ?? 6
        let start = last.adding(days: -7 * (count - 1))
        return .init(start: start, days: (0..<count * 7).map { i in
            let day = start.adding(days: i)
            return day == on ? .soon : done.contains(day) ? .done : day > today ? .ahead : .none
        }, today: today.days(since: start))
    }

    private struct KindOfStep {
        let key: String
        let days: [DayKey]
        let gap: Int, since: Int
        /// It came round at much the same pace; and, once a week, on this day of it.
        let even: Bool
        let weekday: Int?
        let last: TaskItem
        let ids: Set<String>
        /// The words to put it down with again: the latest that count nothing.
        let words: String

        init?(_ key: String, _ own: [TaskItem], today: DayKey) {
            let days = Set(own.map(\.date)).sorted()
            guard days.count > 2, let last = own.last else { return nil }
            let gaps = zip(days.dropFirst(), days).map { $0.days(since: $1) }.sorted()
            (self.key, self.days, self.last, ids) = (key, days, last, Set(own.map(\.id)))
            gap = gaps[gaps.count / 2]
            since = today.days(since: days.last!)
            even = gaps.count { abs($0 - gaps[gaps.count / 2]) <= 1 } * 2 >= gaps.count
            let on = Dictionary(grouping: days, by: \.dayOfWeek).max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }!
            weekday = (6...8).contains(gaps[gaps.count / 2]) && on.value.count * 3 >= days.count * 2 ? on.key : nil
            // (Of the last few, one that says more than the bare word: "Write the script" rather than "Script".)
            let plain = own.filter { Words.numbers($0.title).isEmpty && $0.title.count <= 60 }.suffix(3)
            words = (plain.last { Words.stems($0.title).count > 1 } ?? plain.last ?? last).title
        }
    }

    /// The kinds of step among some tasks: those that say much the same on three days or more ("Apply for a job", "3 applications today"),
    /// told by the words they share.
    private func kinds(of all: [TaskItem]) -> [KindOfStep] {
        var said: Set<Set<String>> = []
        return all.reversed().compactMap { task in
            guard let own = stems[task.id], !own.isEmpty, said.insert(own).inserted else { return nil }
            let alike = all.filter { other in
                let its = stems[other.id] ?? []
                return !its.isEmpty && own.intersection(its).count * 2 >= own.union(its).count
            }
            // (Most of them are tied to the goal.)
            guard alike.count(where: { $0.goalId != nil }) * 2 >= alike.count, let kind = KindOfStep(own.sorted().joined(separator: "."), alike, today: today), kind.gap <= 10 else { return nil }
            return kind
        }
    }

    // MARK: A goal gone quiet

    func quiet(_ goal: Goal) -> Finding? {
        guard run(of: goal) == nil else { return nil }
        let own = forGoal[goal.id] ?? []
        guard !own.contains(where: { !$0.done && $0.date >= today }) else { return nil }
        let last = own.last(where: \.done)?.date, since = today.days(since: last ?? goal.createdDay)
        guard since >= (last == nil ? 3 : 7) else { return nil }
        let step = nextStep(goal), on = quietDays(1, from: tomorrow, among: 3).first ?? tomorrow
        let near = goal.due.map { max(0, 12 - Double($0.days(since: today)) / 10) } ?? 0
        let title = Findings.quoted(goal.title)
        return Finding(kind: .quiet, about: goal.id,
                       says: last == nil ? tr("“{goal}” is still to begin", ["goal": title]) : trn(since, "“{goal}” has been quiet for {n} day", "“{goal}” has been quiet for {n} days", ["goal": title]),
                       asks: step.bare ? tr("Plan an hour for {day}?", ["day": dayTo(on)]) : tr("Put “{title}” on {day}?", ["title": Findings.quoted(step.title), "day": dayTo(on)]),
                       act: tr("Add it"), done: added(on),
                       shows: .weeks(weeks(to: on, done: Set(own.filter(\.done).map(\.date)))),
                       does: [new(step.title, on: on, size: step.size, goal: goal.id, step: step.step)], weight: 66 + near)
    }

    /// What comes next for a goal: its number that grows, the step on offer for it, what they keep doing for it and is due again, or an
    /// hour for it.
    private func nextStep(_ goal: Goal) -> (title: String, size: TaskSize?, step: String?, bare: Bool) {
        if let path = path(goal), let next = path.next { return (next.title, path.last.size, nil, false) }
        if let step = it.steps.filter({ $0.goalId == goal.id }).min(by: { $0.day < $1.day }) { return (step.title, TaskSize(minutes: step.minutes), step.id, false) }
        let own = (forGoal[goal.id] ?? []).filter { $0.done && $0.date >= today.adding(days: -60) }
        if let kind = kinds(of: own).filter({ $0.since >= max(2, $0.gap) }).max(by: { $0.days.count < $1.days.count }) { return (kind.words, kind.last.size, nil, false) }
        let hour = AgentTopic.step(towards: Findings.quoted(goal.title, 48))
        return (hour.title, hour.size, nil, true)
    }

    // MARK: A day with nothing on it

    func free() -> Finding? {
        // (Early on it is this one.)
        let day = it.hour < 12 && has(on: today) == 0 && !it.tasks.contains { $0.date == today } ? today : tomorrow
        guard has(on: day) == 0, done.count > 4 else { return nil }
        // (A day of the week they leave empty is meant to be.)
        let lately = Set(done.filter { $0.date >= today.adding(days: -42) }.map(\.date))
        guard lately.count < 12 || lately.count(where: { $0.dayOfWeek == day.dayOfWeek }) > 1 else { return nil }
        var offers: [AgentOffer] = [], said: Set<String> = [], goals: Set<String> = [], bare = 0
        func put(_ title: String, _ size: TaskSize?, _ goal: String?, _ step: String? = nil) {
            guard offers.count < 3, said.insert(Suggest.habitKey(title)).inserted else { return }
            offers.append(new(title, on: day, size: size, goal: goal, step: step))
        }
        // One step for each goal, the nearest first.
        for goal in it.goals.filter({ run(of: $0) == nil }).sorted(by: { ($0.due?.ordinal ?? .max, $0.createdAt) < ($1.due?.ordinal ?? .max, $1.createdAt) }) {
            // (Not what stands open for it already.)
            guard !ahead.contains(where: { $0.goalId == goal.id && $0.date <= day.adding(days: 1) }) else { continue }
            let step = nextStep(goal)
            // (A bare hour for a goal says little: one of them at the most.)
            guard !step.bare || bare == 0 else { continue }
            if step.bare { bare += 1 }
            put(step.title, step.size, goal.id, step.step)
            goals.insert(goal.id)
        }
        let past = (done + ahead + left).sorted { ($0.date, $0.createdAt) < ($1.date, $1.createdAt) }.map { Suggest.Past(title: $0.title, date: $0.date, done: $0.done, goalId: $0.goalId) }
        for habit in Suggest.habitsFor(day, today: today, past: past) where habit.goalId.map({ !goals.contains($0) }) ?? true {
            put(habit.title, done.last { Suggest.habitKey($0.title) == habit.key }?.size, habit.goalId)
        }
        guard !offers.isEmpty else { return nil }
        let steps = offers.allSatisfy { $0.goalId != nil } && offers.count == goals.count
        return Finding(kind: .free, about: day.description, says: day == today ? tr("Today is still free") : tr("Tomorrow is still free"),
                       asks: steps ? trn(offers.count, "A step for your goal?", "A step for each goal?") : trn(offers.count, "This comes from your own days. Add it?", "These come from your own days. Add them?"),
                       act: offers.count > 1 ? tr("Add {n}", ["n": num(offers.count)]) : tr("Add it"), done: added(day), shows: .tasks, does: offers, weight: it.evening || day == today ? 88 : 72)
    }

    // MARK: Where to begin

    /// With several things to do today, the one to begin with, and why.
    func first() -> Finding? {
        guard it.hour < 21 else { return nil }
        let open = open(on: today)
        guard open.count > 1 else { return nil }
        let soon = Dictionary(it.goals.compactMap { goal in goal.due.map { (goal.id, max(0, $0.days(since: today))) } }) { a, _ in a }
        func score(_ task: TaskItem) -> Double {
            var n = 0.0
            if task.parts?.contains(where: \.done) == true { n += 4 }
            if let at = TaskTime.of(task) { n += at >= it.hour * 60 && at < it.hour * 60 + 90 ? 6 : -4 }
            if let goal = task.goalId { n += 2 + (soon[goal].map { $0 < 60 ? 2 : 1 } ?? 0) }
            n += min(3, Double(today.days(since: GoalDates.day(ofISO: task.createdAt) ?? today)) / 3)
            if (task.size ?? .m).rawValue <= TaskSize.s.rawValue { n += 1 }
            return n
        }
        guard let task = open.enumerated().max(by: { (score($0.element), -$0.offset) < (score($1.element), -$1.offset) })?.element else { return nil }
        // (Its goal is there to be seen, on its card.)
        let parts = task.parts.map(Parts.tally)
        let why = if let parts, parts.got > 0 { tr("{done} of {n} done already.", ["done": num(parts.got), "n": num(parts.of)]) }
            else if task.size == .xs { tr("It takes a minute.") } else if task.size == .s { tr("It takes half an hour at most.") }
            else { trn(open.count - 1, "{n} more can wait.", "{n} more can wait.") }
        return Finding(kind: .first, about: today.description, says: tr("Start with “{title}”", ["title": Findings.quoted(task.title)]), asks: why + " " + Findings.whole(tr("Begin now?")), act: tr("Start|goal"),
                       shows: .tasks, does: [AgentOffer(task)], starts: task.id, weight: it.hour < 11 ? 64 : 40)
    }
}

// MARK: - Words

/// What a title is about, and what it counts, in any language: no dictionary, only how words begin.
private enum Words {
    /// How its words begin, enough to know them again in another form («сценарий», «сценария»; "runs", "run"). Words that go with
    /// anything say nothing.
    static func stems(_ title: String) -> [String] {
        var seen: Set<String> = []
        return title.lowercased().split(whereSeparator: { !$0.isLetter }).compactMap { word -> String? in
            guard word.count > 2 else { return nil }
            let stem = String(word.prefix(word.count > 6 ? 5 : word.count > 4 ? 4 : 3))
            return empty.contains { word == $0 || ($0.count > 4 && word.hasPrefix($0)) } || !seen.insert(stem).inserted ? nil : stem
        }
    }

    /// (The longer ones by how they begin.)
    private static let empty: [String] = [
        "the", "and", "for", "with", "from", "into", "about", "this", "that", "your", "some", "more", "one", "two", "three", "first", "next", "new", "make", "made", "take", "get", "let", "put", "start", "begin", "finish",
        "continue", "prepare", "write", "check", "work", "today", "tomorrow", "week", "weeks", "day", "days", "time", "times", "minut", "hour", "hours", "out", "off", "over", "all", "any", "then", "also",
        "сдела", "делать", "дело", "дела", "начат", "начин", "продолж", "законч", "доделать", "подготов", "выполн", "провер", "написать", "один", "одно", "одну", "одна", "одной", "два", "две", "три", "первы", "перво", "первую",
        "вторую", "второй", "следующ", "новый", "новое", "новую", "новая", "нового", "ещё", "еще", "для", "как", "что", "это", "раз", "раза", "или", "при", "над", "под", "все", "всё", "чтобы", "сегодня", "завтра", "недел", "день",
        "дня", "дней", "минут", "час", "часа", "часов", "мой", "мою", "моё", "мои", "моем", "моём", "свой", "свою",
        "zrobi", "zrób", "robić", "zacząć", "zaczn", "kontynu", "skończ", "przygot", "napisać", "sprawd", "jeden", "jedno", "jedną", "dwa", "dwie", "trzy", "pierwsz", "następn", "nowy", "nowe", "nową", "nowa", "jeszcze", "dla", "jak",
        "oraz", "żeby", "dziś", "jutro", "tydzień", "tygod", "dzień", "dni", "minut", "godzin",
        "зрабі", "рабіць", "пачаць", "пачын", "працяг", "скончыць", "падрыхт", "выкана", "праверы", "напісаць", "адзін", "адно", "адну", "адна", "дзве", "тры", "першы", "першую", "наступн", "новы", "новую", "новае", "яшчэ", "каб", "што",
        "гэта", "сёння", "заўтра", "тыдзень", "тыдн", "дзень", "дзён", "дні", "хвілін", "гадзін",
    ]

    /// A number as a title has it: "40", "2.5", "10,000", "$2,750". What tells the time is none, nor is a part of "1.4.2".
    struct Number {
        let value: Double
        let range: Range<String.Index>
        /// As it is written, with its currency before it.
        let written: String

        /// Another number, written the same way.
        func like(_ n: Double) -> String {
            let lead = written.prefix { !$0.isNumber }, digits = written.dropFirst(lead.count)
            let groups: [Substring] = digits.split(whereSeparator: { !$0.isNumber })
            if let mark = digits.first(where: { !$0.isNumber }), groups.dropFirst().allSatisfy({ $0.count == 3 }), n >= 1000 {
                var out = String(Int(n.rounded())), i = out.count - 3
                while i > 0 {
                    out.insert(mark, at: out.index(out.startIndex, offsetBy: i))
                    i -= 3
                }
                return lead + out
            }
            let whole = abs(n - n.rounded()) < 1e-6
            let point = digits.first { $0 == "," || $0 == "." } ?? "."
            return lead + (whole ? String(Int(n.rounded())) : String(format: "%.1f", n).replacingOccurrences(of: ".", with: String(point)))
        }
    }

    // (Made once, and read only.)
    private static let number = try! NSRegularExpression(pattern: #"(?<![\d:.,\p{L}])([$€£₴₽¥]?)(\d{1,3}(?:[,\x{00A0}\x{202F}]\d{3})+|\d+(?:[.,]\d+)?)(?![\d:]|[.,]\d)"#)

    static func numbers(_ title: String) -> [Number] {
        guard title.contains(where: \.isNumber) else { return [] }
        return number.matches(in: title, range: NSRange(title.startIndex..., in: title)).compactMap { match in
            guard let range = Range(match.range, in: title), let digits = Range(match.range(at: 2), in: title) else { return nil }
            let text = String(title[digits]), groups: [Substring] = text.split(whereSeparator: { !$0.isNumber })
            let thousands = groups.count > 1 && groups.dropFirst().allSatisfy { $0.count == 3 }
            guard let value = Double(thousands ? text.filter(\.isNumber) : text.replacingOccurrences(of: ",", with: ".")) else { return nil }
            return Number(value: value, range: range, written: String(title[range]))
        }
    }
}
