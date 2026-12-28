import Foundation

/// What a week can be made of, for someone who has nothing in it yet: a word to tap, what it says to the agent, and the days it
/// takes, as far as one can tell before the agent has planned it.
struct AgentTopic: Identifiable, Hashable {
    /// Its words as they are kept, in English: it is the same topic in every language.
    private let name, wants, task: String
    /// How many days from today each of its tasks stands.
    private let on: Spread
    let size: TaskSize
    /// The goal of theirs it is a step towards, by its title.
    private let goal: String?

    private init(word: String, says: String, on: Spread, title: String, size: TaskSize, goal: String? = nil) {
        (name, wants, self.on, task, self.size, self.goal) = (word, says, on, title, size, goal)
    }

    var id: String { name }
    var word: String { goal ?? tr(name) }
    var says: String { tr(wants, ["goal": goal ?? ""]) }
    /// The tasks a made-up agent writes for it (the demo).
    var title: String { tr(task, ["goal": goal ?? ""]) }

    private enum Spread: Hashable {
        /// So many days from today.
        case after([Int])
        /// The next Saturday or Sunday (Sunday is 0).
        case next(Int)
        /// The next working days.
        case weekdays(Int)
    }

    func days(from today: DayKey) -> [DayKey] {
        switch on {
        case .after(let days): return days.map(today.adding(days:))
        case .next(let weekday): return (1...7).map(today.adding(days:)).filter { $0.dayOfWeek == weekday }
        case .weekdays(let count): return Array((1...7).map(today.adding(days:)).filter { !$0.isWeekend }.prefix(count))
        }
    }

    static let all: [AgentTopic] = [
        .init(word: mark("Sport"), says: mark("two workouts"), on: .after([1, 4]), title: mark("Workout"), size: .m),
        .init(word: mark("Reading"), says: mark("reading on three evenings"), on: .after([2, 4, 6]), title: mark("Read for 30 minutes"), size: .s),
        .init(word: mark("Family"), says: mark("a call to the family"), on: .next(0), title: mark("Call my family"), size: .s),
        .init(word: mark("Home"), says: mark("an hour for the home"), on: .next(6), title: mark("Tidy up at home"), size: .m),
        .init(word: mark("Study"), says: mark("two hours of study"), on: .weekdays(2), title: mark("Study for an hour"), size: .m),
        .init(word: mark("Work"), says: mark("one big thing at work"), on: .weekdays(1), title: mark("The one big thing at work"), size: .l),
        .init(word: mark("Friends"), says: mark("an evening with friends"), on: .next(6), title: mark("Evening with friends"), size: .m),
    ]

    /// A goal of theirs, as something the week can hold.
    static func step(towards goal: String) -> AgentTopic {
        .init(word: goal, says: mark("a step towards “{goal}”"), on: .after([1]), title: mark("An hour for “{goal}”"), size: .m, goal: goal)
    }

    /// "Two workouts and a call to the family".
    static func said(_ topics: [AgentTopic]) -> String {
        let all = topics.map(\.says)
        let said = all.count < 2 ? all.first ?? "" : tr("{list} and {last}", ["list": all.dropLast().joined(separator: ", "), "last": all[all.count - 1]])
        return said.prefix(1).uppercased() + said.dropFirst()
    }

    /// The same as it goes to the agent.
    static func wish(_ topics: [AgentTopic]) -> String {
        let said = said(topics), wants = said.prefix(1).lowercased() + said.dropFirst()
        return tr("This week: {wants}", ["wants": wants])
    }
}
