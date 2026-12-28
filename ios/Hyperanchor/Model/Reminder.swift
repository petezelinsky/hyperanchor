import Foundation

/// A note the phone shows by itself. They are few, and each is of use the moment it comes: in the morning the day ahead, in the evening
/// what is still open, and a task shortly before the time its own words name. A day with nothing to say has none.
struct Reminder: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case morning, evening, timed }

    /// What can be done with it where it stands, without opening the app.
    enum Answers: String, CaseIterable, Sendable {
        case none
        /// Done, or on to tomorrow.
        case task
        /// One of a goal's days: Done.
        case day
        /// Several: all on to tomorrow.
        case rest
    }

    let kind: Kind
    let day: DayKey
    /// Minutes after that day's midnight.
    let minute: Int
    let title: String
    let body: String
    var answers = Answers.none
    var tasks: [String] = []

    var id: String { "\(kind.rawValue).\(kind == .timed ? tasks.first ?? "" : day.description)" }
    /// What tells it from what stood in its place before.
    var sign: String { [day.description, String(minute), title, body, answers.rawValue, tasks.joined(separator: ",")].joined(separator: "\n") }
}

/// Which notes there are to be, from the tasks as they are now. They are laid out anew with every change.
struct ReminderPlan {
    /// When the person wants which; nil: not at all.
    struct Wishes: Equatable, Sendable {
        /// Minutes after midnight.
        var morning: Int?
        var evening: Int?
        /// Minutes before a task's time.
        var ahead: Int?
    }

    let today: DayKey
    let now: Date
    let wishes: Wishes
    let tasks: (DayKey) -> [TaskItem]
    /// Where a task that is one of a goal's days stands among them.
    let places: [String: Run.Place]
    /// The goals with a day of their own to be reached by.
    let due: (DayKey) -> [Goal]

    /// So many days ahead are laid out: whoever doesn't open the app for a week is left in peace.
    static let days = 7
    /// (iOS keeps 64.)
    static let most = 60

    func make() -> [Reminder] {
        var out: [Reminder] = []
        for offset in 0..<Self.days {
            let day = today.adding(days: offset), open = TaskSorting.inOrder(tasks(day).filter { !$0.done }), all = tasks(day).count
            if let at = wishes.morning, let note = morning(day, at, open) { out.append(note) }
            if let at = wishes.evening, let note = evening(day, at, open, of: all) { out.append(note) }
            if let ahead = wishes.ahead { out += open.compactMap { timed($0, day, ahead) } }
        }
        let midnight = Dictionary(uniqueKeysWithValues: Set(out.map(\.day)).map { ($0, $0.date()) })
        return out.map { ($0, midnight[$0.day]!.addingTimeInterval(TimeInterval($0.minute * 60))) }
            .filter { $0.1 > now }
            .sorted { $0.1 < $1.1 }
            .prefix(Self.most).map(\.0)
    }

    // MARK: Each of them

    /// "5 tasks today", and which; a goal that is due is the last line.
    private func morning(_ day: DayKey, _ at: Int, _ open: [TaskItem]) -> Reminder? {
        let goals = due(day).first.map { tr("“{title}” is due today", ["title": $0.title]) }
            ?? due(day.adding(days: 1)).first.map { tr("“{title}” is due tomorrow", ["title": $0.title]) }
            ?? due(day.adding(days: 7)).first.map { tr("“{title}” is due in a week", ["title": $0.title]) }
        guard !open.isEmpty else { return goals.map { Reminder(kind: .morning, day: day, minute: at, title: $0, body: "") } }
        return Reminder(kind: .morning, day: day, minute: at, title: trn(open.count, "{n} task today", "{n} tasks today"),
                        body: (lines(open, most: goals == nil ? 3 : 2) + [goals].compactMap(\.self)).joined(separator: "\n"), tasks: open.map(\.id))
    }

    /// "2 left today", and which. One alone is itself the note, with a tick right there.
    private func evening(_ day: DayKey, _ at: Int, _ open: [TaskItem], of all: Int) -> Reminder? {
        guard let first = open.first else { return nil }
        guard open.count == 1 else {
            let plain = open.filter { places[$0.id] == nil }
            return Reminder(kind: .evening, day: day, minute: at, title: trn(open.count, "{n} left today|tasks", "{n} left today|tasks"),
                            body: lines(open, most: 3).joined(separator: "\n"), answers: plain.isEmpty ? .none : .rest, tasks: plain.map(\.id))
        }
        let place = places[first.id]
        let body = place.map { tr("Day {n} of {count} isn’t ticked yet", ["n": num($0.n), "count": num($0.count)]) }
            ?? (all > 1 ? tr("The last one for today") : tr("Still open today"))
        return Reminder(kind: .evening, day: day, minute: at, title: first.title, body: body, answers: place == nil ? .task : .day, tasks: [first.id])
    }

    /// "Dentist at 10:00", a quarter of an hour before; its note says what to bring.
    private func timed(_ task: TaskItem, _ day: DayKey, _ ahead: Int) -> Reminder? {
        guard let time = TaskTime.of(task) else { return nil }
        let soon = ahead == 0 ? tr("Now|reminder") : ahead == 60 ? tr("In an hour") : trn(ahead, "In {n} minute", "In {n} minutes")
        let note = task.notes.prefix { !$0.isNewline }.trimmingCharacters(in: .whitespaces)
        return Reminder(kind: .timed, day: day, minute: max(0, time - ahead), title: task.title, body: note.isEmpty ? soon : "\(soon)\n\(note)",
                        answers: places[task.id] == nil ? .task : .day, tasks: [task.id])
    }

    /// Tasks one under another; those that don't fit are counted: "Call Mom and 2 more".
    private func lines(_ tasks: [TaskItem], most: Int) -> [String] {
        guard tasks.count > most else { return tasks.map(\.title) }
        let last = tr("{title} and {n} more", ["title": TaskStore.quoted(tasks[most - 1].title), "n": num(tasks.count - most)])
        return tasks.prefix(most - 1).map(\.title) + [last]
    }
}
