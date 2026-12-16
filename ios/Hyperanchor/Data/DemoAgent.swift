import Foundation

/// What the demo's agent keeps (the server's agent_runs and agent_items, and the settings on the profile): its morning for
/// each day, what it made for each task with the earlier results Undo brings back, and the settings.
struct DemoAgentDesk: Sendable {
    struct Kept: Sendable {
        var item: AgentItem
        /// Earlier results, the latest last (Undo), and the ones Undo took back (Redo).
        var versions: [AgentBody] = []
        var redo: [AgentBody] = []
    }

    var auto = false
    var notes = ""
    var runs: [String: AgentRun] = [:]
    var kept: [String: Kept] = [:]
}

/// The agent on the demo's in-memory server: no model, so what it makes comes from the task's words, the way a person
/// would start them. It behaves like the real routes (`/api/agent/*`): the same answers, the same errors, a morning that
/// streams in task by task, and it spends from the same day's tokens as the rest of the demo's AI.
extension DemoBackend {
    /// What one more request about a result needs, and a morning's next task, a task given (the server's estimates).
    private static let requestNeed = 2600
    private static let morningNeed = 2400
    private static let taskNeed = 3000

    /// Fixes today's tokens left (`-aiLeft`, with `-demo`): the agent's "out of tokens" in screenshots and tests.
    func setTokensLeft(_ left: Int) {
        tokensUsed = max(0, tokenLimit - max(0, left))
    }

    private var tokensLeft: Int { max(0, tokenLimit - tokensUsed) }

    /// Nothing goes to the AI before the person allows it (AIConsent), here as on the real server's client.
    private func aiAllowed() throws {
        guard AIGate.isOpen else { throw AgentProblem.notConfigured }
    }

    private func agentTrip() async throws {
        do { try await roundTrip() } catch { throw AgentProblem.offline }
    }

    private func withNeed(_ item: AgentItem) -> AgentItem {
        var item = item
        item.need = item.kind == .ask || item.kind.changeable(inParts: false) ? Self.requestNeed : 0
        return item
    }

    /// The day's open tasks the agent hasn't seen, in the person's own order.
    private func unseen(_ day: DayKey) -> [TaskItem] {
        TaskSorting.sorted(tasks.values.filter { $0.date == day && !$0.done && agentDesk.kept[$0.id] == nil }, by: .manual)
    }

    func agentDay(_ day: DayKey) async throws -> AgentDay {
        try await agentTrip()
        let all: [AgentItem] = agentDesk.kept.values.map(\.item).sorted { (a: AgentItem, b: AgentItem) in a.createdAt < b.createdAt }
        let items: [AgentItem] = all.filter { (i: AgentItem) in tasks[i.taskId]?.date == day }.map { (i: AgentItem) in withNeed(i) }
        let asked: [AgentItem] = all.filter { (i: AgentItem) in i.kind == .ask && i.answer != nil && tasks[i.taskId] != nil }
        let waiting: [AgentDay.Waiting] = asked.prefix(5).map { (i: AgentItem) in AgentDay.Waiting(taskId: i.taskId, answer: i.answer ?? "", need: Self.requestNeed) }
        return AgentDay(ready: true, auto: agentDesk.auto, notes: agentDesk.notes, run: agentDesk.runs[day.description], items: items,
                        left: tokensLeft, limit: tokenLimit,
                        need: .init(morning: unseen(day).isEmpty ? 0 : Self.morningNeed, task: Self.taskNeed), waiting: Array(waiting))
    }

    func agentSettings(auto: Bool?, notes: String?) async throws -> AgentSettings {
        try await agentTrip()
        if let auto { agentDesk.auto = auto }
        if let notes { agentDesk.notes = String(AgentRules.plain(notes).trimmingCharacters(in: .whitespacesAndNewlines).prefix(AgentRules.notesMax)) }
        return AgentSettings(auto: agentDesk.auto, notes: agentDesk.notes)
    }

    func agentRun(day: DayKey, lang: String) async throws -> AsyncThrowingStream<AgentEvent, Error> {
        try aiAllowed()
        try await agentTrip()
        agentDesk.auto = true
        let key = day.description
        if let was = agentDesk.runs[key], was.endedAt != nil || was.working { throw AgentProblem("ran", status: 409, run: was) }
        let list = Array(unseen(day).prefix(12))
        if list.isEmpty && agentDesk.runs[key] == nil { throw AgentProblem("empty", status: 422) }
        if !list.isEmpty && tokensLeft < Self.morningNeed { throw AgentProblem("limit", status: 429) }
        var run = agentDesk.runs[key] ?? AgentRun(day: key, startedAt: TaskItem.timestamp(), endedAt: nil, working: true, seen: 0, started: 0, tokens: 0)
        run.working = true
        agentDesk.runs[key] = run
        let pause = latency * 6
        let (stream, continuation) = AsyncThrowingStream<AgentEvent, Error>.makeStream()
        // The morning goes on if the page goes away, as on the server.
        Task {
            continuation.yield(.start(list.map(\.id)))
            let ended = await self.goThrough(list, day: key, pause: pause) { continuation.yield(.item($0)) }
            continuation.yield(ended)
            continuation.finish()
        }
        return stream
    }

    /// The morning itself: each task read in turn, what was made kept and sent on as it is written; how it ended.
    private func goThrough(_ list: [TaskItem], day: String, pause: Duration, send: @Sendable (AgentItem) -> Void) async -> AgentEvent {
        var tokens = 160
        var error: String?
        for task in list {
            try? await Task.sleep(for: pause)
            // The rest waits for tomorrow's tokens: a morning that stopped half way goes on from here.
            guard tokensLeft - tokens >= 300 else { error = "limit"; break }
            // Deleted, or given to the agent meanwhile: passed over.
            guard tasks[task.id] != nil, agentDesk.kept[task.id] == nil else { continue }
            let made = Self.made(for: task, notes: agentDesk.notes)
            let item = AgentItem(taskId: task.id, kind: made.kind, question: made.question, body: made.body, createdAt: TaskItem.timestamp())
            agentDesk.kept[task.id] = .init(item: item)
            agentDesk.runs[day]?.seen += 1
            if made.kind.started { agentDesk.runs[day]?.started += 1 }
            tokens += 300
            send(withNeed(item))
        }
        _ = try? spend(min(tokens, tokensLeft))
        agentDesk.runs[day]?.tokens += tokens
        agentDesk.runs[day]?.working = false
        if let error { return .error(error) }
        agentDesk.runs[day]?.endedAt = TaskItem.timestamp()
        guard let run = agentDesk.runs[day] else { return .error("failed") }
        return .done(run, left: tokensLeft)
    }

    func agentAnswer(taskId: String, answer: String, lang: String) async throws -> AgentAnswer {
        try aiAllowed()
        try await agentTrip()
        let words = AgentRules.oneLine(answer)
        guard !words.isEmpty, words.count <= AgentRules.answerMax else { throw AgentProblem("Invalid answer", status: 400) }
        guard var kept = agentDesk.kept[taskId], let task = tasks[taskId] else { throw AgentProblem("Not found", status: 404) }
        guard kept.item.kind == .ask, let question = kept.item.question else { throw AgentProblem("answered", status: 409, item: withNeed(kept.item)) }
        // Too few tokens: the answer waits with the question, and is sent again once there are.
        guard tokensLeft >= Self.requestNeed else {
            kept.item.answer = words
            agentDesk.kept[taskId] = kept
            throw AgentProblem("limit", status: 429, item: withNeed(kept.item))
        }
        try? await Task.sleep(for: latency * 5)
        let made = Self.answered(task, question: question, answer: words)
        kept.item.kind = made.kind
        kept.item.body = made.body
        kept.item.answer = words
        agentDesk.kept[taskId] = kept
        let left = try spend(720)
        return AgentAnswer(item: withNeed(kept.item), tokens: 720, left: left)
    }

    func agentChange(taskId: String, words: String, text: String?, lang: String) async throws -> AgentChange {
        try aiAllowed()
        try await agentTrip()
        let ask = AgentRules.oneLine(words)
        guard !ask.isEmpty, ask.count <= AgentRules.wordsMax else { throw AgentProblem("Invalid words", status: 400) }
        guard var kept = agentDesk.kept[taskId], tasks[taskId] != nil else { throw AgentProblem("Not found", status: 404) }
        guard kept.item.kind.changeable(inParts: false) else { throw AgentProblem("unchangeable", status: 409, item: withNeed(kept.item)) }
        if let text, kept.item.kind == .letter, text != kept.item.body.text {
            kept.item.body.text = text
            agentDesk.kept[taskId] = kept
        }
        guard tokensLeft >= Self.requestNeed else { throw AgentProblem("limit", status: 429) }
        try? await Task.sleep(for: latency * 5)
        let left = try spend(640)
        let lower = ask.lowercased()
        if ["look up", "search", "find out", "online", "the web", "price"].contains(where: lower.contains) {
            let title = tasks[taskId]?.title ?? ""
            return AgentChange(web: "For my task “\(title)”: \(ask). Look it up and tell me what you find, with links.", tokens: 640, left: left)
        }
        guard let body = Self.changed(kept.item, words: ask, notes: agentDesk.notes) else { return AgentChange(same: true, tokens: 640, left: left) }
        kept.versions.append(kept.item.body)
        kept.redo = []
        kept.item.body = body
        kept.item.undo = kept.versions.count
        kept.item.redo = 0
        agentDesk.kept[taskId] = kept
        return AgentChange(item: withNeed(kept.item), tokens: 640, left: left)
    }

    func agentGive(day: DayKey, title: String, id: String, lang: String) async throws -> AgentGiven {
        try aiAllowed()
        try await agentTrip()
        let words = AgentRules.oneLine(title)
        guard !words.isEmpty, words.count <= TaskItem.titleMax else { throw AgentProblem("Invalid title", status: 400) }
        let same = tasks.values.filter { $0.date == day && Self.sameWords($0.title) == Self.sameWords(words) }.min { $0.createdAt < $1.createdAt }
        if same?.done == true { throw AgentProblem("done", status: 409) }
        if let same, let kept = agentDesk.kept[same.id], kept.item.kind != .none { return AgentGiven(task: same, item: withNeed(kept.item)) }
        var task: TaskItem
        if let same {
            task = same
        } else {
            if tasks[id] != nil { throw AgentProblem("exists", status: 409) }
            let now = TaskItem.timestamp()
            task = TaskItem(id: id, date: day, title: words, notes: "", done: false, size: Self.sizeOf(words), createdAt: now, updatedAt: now)
            tasks[id] = task
        }
        // Added all the same: the agent goes through it once the tokens start over.
        guard tokensLeft >= Self.taskNeed else { throw AgentProblem("limit", status: 429, task: task) }
        try? await Task.sleep(for: latency * 6)
        let made = Self.made(for: task, notes: agentDesk.notes)
        let item = AgentItem(taskId: task.id, kind: made.kind, question: made.question, body: made.body, createdAt: TaskItem.timestamp())
        agentDesk.kept[task.id] = .init(item: item)
        let left = try spend(760)
        return AgentGiven(task: task, item: withNeed(item), tokens: 760, left: left)
    }

    func agentEdit(taskId: String, change: AgentEdit) async throws -> AgentItem {
        try await agentTrip()
        guard var kept = agentDesk.kept[taskId], tasks[taskId] != nil else { throw AgentProblem("Not found", status: 404) }
        let kind = kept.item.kind
        let fits = (change.text == nil || kind == .letter || kind == .web) && (change.ticks == nil || kind == .questions) && (change.opened == nil || kind == .web)
        guard fits else { throw AgentProblem("wrong_kind", status: 409, item: withNeed(kept.item)) }
        switch change.step {
        case .undo:
            guard let back = kept.versions.popLast() else { throw AgentProblem("no_step", status: 409, item: withNeed(kept.item)) }
            kept.redo.append(kept.item.body)
            kept.item.body = back
        case .redo:
            guard let again = kept.redo.popLast() else { throw AgentProblem("no_step", status: 409, item: withNeed(kept.item)) }
            kept.versions.append(kept.item.body)
            kept.item.body = again
        case nil:
            break
        }
        kept.item.undo = kept.versions.count
        kept.item.redo = kept.redo.count
        if let text = change.text { kept.item.body.text = text }
        if let ticks = change.ticks { kept.item.ticks = ticks }
        if change.opened == true, kept.item.openedAt == nil { kept.item.openedAt = TaskItem.timestamp() }
        agentDesk.kept[taskId] = kept
        return withNeed(kept.item)
    }

    // MARK: What the demo's agent makes

    struct Made: Sendable {
        var kind: AgentKind
        var question: String?
        var body = AgentBody()
    }

    /// The day's words, as two writings of a title are told to be the same.
    private static func sameWords(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    /// Who a task is about: the word after "to" or "with", or a name it starts with a verb before ("Call Mom").
    private static func person(in title: String) -> String? {
        let words = title.split(separator: " ").map(String.init)
        if let i = words.firstIndex(where: { ["to", "with"].contains($0.lowercased()) }), i + 1 < words.count, words[i + 1].first?.isUppercase == true {
            return words[i + 1].trimmingCharacters(in: .punctuationCharacters)
        }
        if words.count >= 2, words[1].first?.isUppercase == true { return words[1].trimmingCharacters(in: .punctuationCharacters) }
        return nil
    }

    /// What it's about: the words after "about", if any.
    private static func topic(in title: String) -> String? {
        guard let range = title.range(of: " about ", options: .caseInsensitive) else { return nil }
        let rest = title[range.upperBound...].trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : rest
    }

    static func made(for task: TaskItem, notes: String) -> Made {
        let t = task.title.lowercased()
        let has = { (keys: [String]) in keys.contains { t.contains($0) } }
        if has(["reply", "email", "write to", "thank", "invite", "letter", "follow up", "message"]) {
            return Made(kind: .letter, body: AgentBody(text: letter(task, notes: notes)))
        }
        if has(["find", "research", "compare", "look up", "flight", "hotel", "best ", "price", "which "]) {
            return Made(kind: .web, body: AgentBody(text: webPrompt(task)))
        }
        if has(["call", "meeting", "interview", "1:1", "dentist", "doctor", "appointment"]) {
            if task.notes.isEmpty, let who = person(in: task.title), !t.contains("dentist") {
                return Made(kind: .ask, question: "What do you want to talk about with \(who)?")
            }
            return Made(kind: .questions, body: AgentBody(items: callLines(task)))
        }
        if has(["review", "plan", "prepare", "draft", "write the", "clean up", "organize", "quarterly", "retro", "newsletter", "slides", "update"]) {
            return Made(kind: .parts, body: AgentBody(parts: parts(task)))
        }
        return Made(kind: .none)
    }

    private static func letter(_ task: TaskItem, notes: String) -> String {
        let who = person(in: task.title) ?? "there"
        let about = topic(in: task.title)
        let line = about.map { "Thanks for your message about \($0). That works for me, and I’ll come back to you with the details by tomorrow." }
            ?? "Thanks for getting in touch. Here is a quick note to keep things moving: I’ll come back to you with the details by tomorrow."
        return "Hi \(who),\n\n\(line)\n\nBest,\n\(user.name.split(separator: " ").first.map(String.init) ?? user.name)"
    }

    private static func webPrompt(_ task: TaskItem) -> String {
        "\(task.title). Give me three good options with the price, what sets each apart and a link, and say which one you would pick and why."
    }

    private static func callLines(_ task: TaskItem) -> [String] {
        let t = task.title.lowercased()
        if t.contains("dentist") || t.contains("doctor") {
            return ["Is the crown covered by my insurance?", "How long will the visit take?", "Is there anything to avoid before it?",
                    "When should I come back for a check-up?"]
        }
        return ["What has changed since we last spoke?", "What do you need from me?", "What is the next step, and by when?"]
    }

    private static func parts(_ task: TaskItem) -> [AgentPart] {
        let t = task.title.lowercased()
        if t.contains("feedback") {
            return [AgentPart(title: "Read through all the comments", size: 1), AgentPart(title: "Group them by screen", size: 1),
                    AgentPart(title: "Reply to the ones you agree with", size: 2), AgentPart(title: "List what to discuss with the designer", size: 1)]
        }
        if t.contains("newsletter") {
            return [AgentPart(title: "Pick the three stories", size: 1), AgentPart(title: "Write the opening paragraph", size: 2),
                    AgentPart(title: "Add the links and pictures", size: 1), AgentPart(title: "Send a test to yourself", size: 0)]
        }
        return [AgentPart(title: "Gather what you need", size: 1), AgentPart(title: "Do a first rough pass", size: 2),
                AgentPart(title: "Look it over and finish", size: 1)]
    }

    /// The question answered: a call's things to ask start with what the person wants to talk about.
    private static func answered(_ task: TaskItem, question: String, answer: String) -> Made {
        let first = answer.prefix(1).uppercased() + answer.dropFirst()
        let lines = [first.hasSuffix("?") ? first : "\(first)?", "How are you feeling this week?", "Do you need anything from the shop?",
                     "When can we see each other next?"]
        return Made(kind: .questions, question: question, body: AgentBody(items: lines))
    }

    /// A change in a few words: shorter, more formal, fewer or more, or something to add. Nil: it reads that way already.
    private static func changed(_ item: AgentItem, words: String, notes: String) -> AgentBody? {
        let w = words.lowercased()
        var body = item.body
        let added: String? = w.hasPrefix("add ") ? String(words.dropFirst(4)).trimmingCharacters(in: .whitespaces) : nil
        switch item.kind {
        case .letter:
            var text = body.text ?? ""
            if w.contains("short") {
                let paragraphs = text.components(separatedBy: "\n\n")
                if paragraphs.count > 2 {
                    let line = paragraphs[1].components(separatedBy: ". ").first ?? paragraphs[1]
                    text = [paragraphs[0], line.hasSuffix(".") ? line : "\(line).", paragraphs[paragraphs.count - 1]].joined(separator: "\n\n")
                }
            } else if w.contains("formal") {
                text = text.replacingOccurrences(of: "Hi ", with: "Dear ").replacingOccurrences(of: "Best,", with: "Kind regards,")
                    .replacingOccurrences(of: "Thanks", with: "Thank you").replacingOccurrences(of: "I’ll", with: "I will")
            } else if let added, !added.isEmpty {
                var paragraphs = text.components(separatedBy: "\n\n")
                let sentence = (added.prefix(1).uppercased() + added.dropFirst()).trimmingCharacters(in: .punctuationCharacters) + "."
                paragraphs.insert(sentence, at: max(1, paragraphs.count - 1))
                text = paragraphs.joined(separator: "\n\n")
            }
            if text == body.text { return nil }
            body.text = text
        case .parts:
            var parts = body.parts ?? []
            if w.contains("fewer"), parts.count > 2 {
                parts.removeLast()
            } else if w.contains("smaller") || w.contains("more") {
                parts = parts.flatMap { $0.size >= 2 ? [AgentPart(title: $0.title, size: 1), AgentPart(title: "Finish: \($0.title.lowercased())", size: 1)] : [$0] }
                if parts == body.parts { parts.append(AgentPart(title: "Check it once more", size: 0)) }
            } else if let added, !added.isEmpty {
                parts.append(AgentPart(title: added.prefix(1).uppercased() + added.dropFirst(), size: 1))
            }
            if parts == body.parts { return nil }
            body.parts = parts
        case .questions:
            var lines = body.items ?? []
            if w.contains("fewer"), lines.count > 2 {
                lines.removeLast()
            } else if w.contains("more"), lines.count < AgentRules.callMax {
                lines.append("Is there anything else I should know?")
            } else if let added, !added.isEmpty, lines.count < AgentRules.callMax {
                let line = added.prefix(1).uppercased() + added.dropFirst()
                lines.append(line.hasSuffix("?") ? line : "\(line)?")
            }
            if lines == body.items { return nil }
            body.items = lines
        default:
            return nil
        }
        return body
    }
}
