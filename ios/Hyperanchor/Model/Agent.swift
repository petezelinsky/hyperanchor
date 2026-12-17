import Foundation

/*
 * The agent (the Agent page; src/lib/agent.ts and the Agent types in src/lib/types.ts): every morning it goes through the
 * person's tasks for the day and starts the ones it can. It drafts the letter, suggests parts for a big task, lists what
 * to ask on a call; for a task that needs the web it writes what to ask Claude, which has the web. When it knows too
 * little it asks one question. It never sends, buys or books anything. The rules both sides keep.
 */

/// What the agent made for a task: a question for the person ("ask"), a letter, parts for a big task, things to ask on a
/// call ("questions"), a prompt for Claude when the task needs the web, or nothing it can do ("none": left to the person).
enum AgentKind: String, Codable, Hashable, Sendable {
    case ask, letter, parts, questions, web, none

    /// Something the person can use: the agent started the task.
    var started: Bool { self == .letter || self == .parts || self == .questions }

    /// What a few words of the person's can change: what the agent started, but not parts already taken (the task's own).
    func changeable(inParts: Bool) -> Bool { started && !(self == .parts && inParts) }
}

/// One part the agent suggests for a big task (the web's `SplitPart`): its words and its size, 0 (XS) to 5 (XXL).
struct AgentPart: Codable, Hashable, Sendable {
    var title: String
    var size: Int

    var taskSize: TaskSize? { TaskSize(rawValue: size) }
}

/// The result itself: a letter or a web prompt is `text`, a big task's `parts` are as Claude offers them, a call `items`.
struct AgentBody: Codable, Hashable, Sendable {
    var text: String?
    var parts: [AgentPart]?
    var items: [String]?
}

/// What the agent made for one of the day's tasks (`AgentItem`).
struct AgentItem: Codable, Hashable, Sendable, Identifiable {
    var taskId: String
    var kind: AgentKind
    /// What the agent asked, when it knew too little: kept with the answer once the task is done.
    var question: String?
    var body: AgentBody
    /// The person's answer to the question; while the kind is still "ask", it waits for tokens.
    var answer: String?
    /// The call's questions already asked, by their words: a line stays ticked while its words stay.
    var ticks: [String]
    /// When the web prompt was opened in Claude (ISO 8601).
    var openedAt: String?
    /// How many earlier results Undo can bring back after a change, and Redo after an Undo.
    var undo: Int
    var redo: Int
    /// ISO 8601, as the server writes it.
    var createdAt: String
    /// A request is on it right now (an answer, a change, a task given), here or on another device: what it makes comes.
    var working: Bool
    /// The tokens one more request about it needs right now; 0 when there is nothing to ask of it.
    var need: Int

    var id: String { taskId }

    init(taskId: String, kind: AgentKind, question: String? = nil, body: AgentBody = AgentBody(), answer: String? = nil, ticks: [String] = [],
         openedAt: String? = nil, undo: Int = 0, redo: Int = 0, createdAt: String, working: Bool = false, need: Int = 0) {
        self.taskId = taskId
        self.kind = kind
        self.question = question
        self.body = body
        self.answer = answer
        self.ticks = ticks
        self.openedAt = openedAt
        self.undo = undo
        self.redo = redo
        self.createdAt = createdAt
        self.working = working
        self.need = need
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        taskId = try c.decode(String.self, forKey: .taskId)
        kind = (try? c.decode(AgentKind.self, forKey: .kind)) ?? .none
        question = try c.decodeIfPresent(String.self, forKey: .question)
        body = (try? c.decodeIfPresent(AgentBody.self, forKey: .body)) ?? AgentBody()
        answer = try c.decodeIfPresent(String.self, forKey: .answer)
        ticks = (try? c.decodeIfPresent([String].self, forKey: .ticks)) ?? []
        openedAt = try c.decodeIfPresent(String.self, forKey: .openedAt)
        undo = (try? c.decodeIfPresent(Int.self, forKey: .undo)) ?? 0
        redo = (try? c.decodeIfPresent(Int.self, forKey: .redo)) ?? 0
        createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        working = (try? c.decodeIfPresent(Bool.self, forKey: .working)) ?? false
        need = (try? c.decodeIfPresent(Int.self, forKey: .need)) ?? 0
    }

    /// The agent's question waits for the person: no answer yet, or one kept for later that today's tokens now cover
    /// (`asksYou`).
    func asksYou(left: Int) -> Bool { kind == .ask && !working && !(answer != nil && need > left) }
}

/// The agent's morning (`AgentRun`): when it began and finished (null until it has), whether it is going through the
/// tasks right now, how many tasks it went through and how many it started, and what it took in tokens.
struct AgentRun: Codable, Hashable, Sendable {
    var day: String
    var startedAt: String
    var endedAt: String?
    var working: Bool
    var seen: Int
    var started: Int
    var tokens: Int
}

/// The Agent page for a day (`AgentDay`): the settings, the morning, what the agent made for the day's tasks, and
/// today's tokens.
struct AgentDay: Codable, Hashable, Sendable {
    struct Need: Codable, Hashable, Sendable {
        /// The morning: its next task, at the least (0 when no task waits for it).
        var morning: Int
        /// A task given to the agent.
        var task: Int
    }

    /// An answer kept for when there are tokens: sent once today's tokens cover what it needs.
    struct Waiting: Codable, Hashable, Sendable {
        var taskId: String
        var answer: String
        var need: Int
    }

    /// This server can reach Claude.
    var ready: Bool
    /// It goes through the day every morning.
    var auto: Bool
    /// What the agent should know, read with every task.
    var notes: String
    var run: AgentRun?
    var items: [AgentItem]
    var left: Int
    var limit: Int
    var need: Need
    var waiting: [Waiting]
}

/// The agent's settings, as the server keeps them.
struct AgentSettings: Codable, Hashable, Sendable {
    var auto: Bool
    var notes: String
}

/// What the morning's request streams back, a line of JSON each (`RunEvent`): the tasks it goes through (in order), what
/// it made for each as soon as it is written, and how it ended.
enum AgentEvent: Hashable, Sendable {
    case start([String])
    case item(AgentItem)
    case done(AgentRun, left: Int)
    case error(String)
}

extension AgentEvent: Decodable {
    private enum Keys: String, CodingKey { case type, tasks, item, run, left, error }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        switch try c.decode(String.self, forKey: .type) {
        case "start": self = .start(try c.decode([String].self, forKey: .tasks))
        case "item": self = .item(try c.decode(AgentItem.self, forKey: .item))
        case "done": self = .done(try c.decode(AgentRun.self, forKey: .run), left: try c.decode(Int.self, forKey: .left))
        default: self = .error((try? c.decode(String.self, forKey: .error)) ?? "failed")
        }
    }
}

/// What the person did with a result (`ItemChange`): its words edited, a call's questions ticked off, the prompt opened in
/// Claude, or a step back or forward through its changes.
struct AgentEdit: Codable, Hashable, Sendable {
    enum Step: String, Codable, Sendable { case undo, redo }

    var text: String?
    var ticks: [String]?
    var step: Step?
    var opened: Bool?

    var isEmpty: Bool { text == nil && ticks == nil && step == nil && opened == nil }
}

/// An answer to the agent's question, made into the thing itself: the item, what it took, today's tokens left.
struct AgentAnswer: Decodable, Hashable, Sendable {
    var item: AgentItem
    var tokens: Int
    var left: Int
}

/// A change asked for in a few words: the item as changed, or `same` (it already reads that way), or `web` (what to ask
/// Claude: the change needs the web); what it took and the tokens left.
struct AgentChange: Decodable, Hashable, Sendable {
    var item: AgentItem?
    var same: Bool?
    var web: String?
    var tokens: Int
    var left: Int
}

/// A task given to the agent: the task (added to the day, or the day's own by these words) and what the agent made of it;
/// what it took, when it went to Claude.
struct AgentGiven: Decodable, Hashable, Sendable {
    var task: TaskItem
    var item: AgentItem
    var tokens: Int?
    var left: Int?
}

/// Why a request to the agent didn't go through, in the server's word (`offline` when nothing came back), with what the
/// server kept and sent back with it: the item as it is, the task (given, added all the same), the morning.
struct AgentProblem: Error, Hashable, Sendable {
    var code: String
    var status: Int
    var item: AgentItem?
    var task: TaskItem?
    var run: AgentRun?

    init(_ code: String, status: Int, item: AgentItem? = nil, task: TaskItem? = nil, run: AgentRun? = nil) {
        self.code = code
        self.status = status
        self.item = item
        self.task = task
        self.run = run
    }

    static let offline = AgentProblem("offline", status: 0)
    static let notConfigured = AgentProblem("not_configured", status: 503)

    /// Worth sending again by itself: no network, or trouble on the server (`later` in useAgent.ts).
    var later: Bool { status == 0 || status >= 500 }

    /// The error body as the server sends it: `{ error, item?, task?, run? }`.
    static func decode(_ data: Data, status: Int) -> AgentProblem {
        struct Body: Decodable {
            var error: String?
            var item: AgentItem?
            var task: TaskItem?
            var run: AgentRun?
        }
        let body = try? JSONDecoder().decode(Body.self, from: data)
        return AgentProblem(body?.error ?? "failed", status: status, item: body?.item, task: body?.task, run: body?.run)
    }
}

/// The rules the server and the page share (src/lib/agent.ts).
enum AgentRules {
    /// What the person writes: what the agent should know, an answer to its question, the change they want.
    static let notesMax = 300
    static let answerMax = 500
    static let wordsMax = 300
    /// A letter or a prompt for Claude, as the agent writes it or the person edits it.
    static let textMax = 4000
    /// The things to ask on a call (at most this many, each a line).
    static let callMax = 8
    /// What the agent typically takes, in tokens, for the words that say so: a morning of some six tasks, and an answer,
    /// a change or a task given to it.
    static let morningAbout = 1100
    static let requestAbout = 800
    /// The most a link to Claude carries of what it asks, encoded: a longer address may be turned away on the way (414).
    static let linkAskMax = 6000

    /// The person's words without the control characters a field can't hold (the web's `plain`: tabs and line breaks stay).
    static func plain(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { u in
            let v = u.value
            return !(v <= 0x08 || v == 0x0B || v == 0x0C || (0x0E...0x1F).contains(v) || v == 0x7F)
        }))
    }

    /// One line of the person's words, its spaces folded (`oneLine` without the limit).
    static func oneLine(_ s: String) -> String {
        plain(s).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// Claude on the web, asked `prompt`: it has the web, and with Hyperanchor connected it can tick the task off. A prompt
    /// too long for an address is cut at a whole character (`cut`), and the page offers to copy all of it.
    static func claudeLink(_ prompt: String) -> (url: URL, cut: Bool) {
        let whole = plain(prompt)
        var ask = ""
        var cut = false
        for scalar in whole.unicodeScalars {
            let one = String(scalar).addingPercentEncoding(withAllowedCharacters: .uriComponent) ?? ""
            if ask.utf16.count + one.utf16.count > linkAskMax {
                cut = true
                break
            }
            ask += one
        }
        return (URL(string: "https://claude.ai/new?q=\(ask)")!, cut)
    }

    /// The language the app is in: what the agent writes in when a task's own language is unclear. The app speaks English.
    static let lang = "en"
}
