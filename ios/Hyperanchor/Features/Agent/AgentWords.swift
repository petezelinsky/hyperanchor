import Foundation

/// What the Agent page says, word for word as the web's AgentView.tsx and AgentRow.tsx say it.
@MainActor
enum AgentWords {
    /// "1,100", as the web writes numbers.
    static func num(_ n: Int) -> String { UsageSummary.count(n) }

    /// What a row's end says it has: a word or two, how it reads (`quiet`: gray; `you`: it waits for the person), and
    /// whether the agent is at work on it.
    struct Label: Equatable {
        enum Tone { case normal, quiet, you }
        var text: String
        var tone: Tone = .normal
        var working = false
    }

    /// What the agent has for the task, in a word or two at the end of its row (`parts`: the task's own, once split;
    /// `short`: too few tokens to ask more of it).
    static func label(_ item: AgentItem?, parts own: [TaskPart]? = nil, busy: AgentModel.Busy?, reading: Bool, short: Bool) -> Label? {
        if let busy { return Label(text: busy == .answer ? "Preparing…" : "Changing…", tone: .quiet, working: true) }
        guard let item else { return reading ? Label(text: "Reading…", tone: .quiet, working: true) : nil }
        // On it from another device: an answer, a change, a task just given.
        if item.working {
            return Label(text: item.kind == .ask ? "Preparing…" : item.kind == .none ? "Reading…" : "Changing…", tone: .quiet, working: true)
        }
        switch item.kind {
        case .ask:
            // An answer kept for when there are tokens again.
            return item.answer != nil && short ? Label(text: "Waiting for tokens", tone: .quiet) : Label(text: "Needs your answer", tone: .you)
        case .letter:
            return Label(text: "Draft ready")
        case .parts:
            if let own, !own.isEmpty {
                let (got, of) = Parts.tally(own)
                return Label(text: "\(num(got)) of \(num(of))")
            }
            let n = item.body.parts?.count ?? 0
            return Label(text: n == 1 ? "1 part" : "\(num(n)) parts")
        case .questions:
            let n = item.body.items?.count ?? 0
            return Label(text: n == 1 ? "1 thing to ask" : "\(num(n)) things to ask")
        case .web:
            return item.openedAt != nil ? Label(text: "Opened in Claude", tone: .quiet) : Label(text: "Needs the web")
        case .none:
            return Label(text: "Left to you", tone: .quiet)
        }
    }

    /// What the agent made for a task, as VoiceOver hears it once it is there: the task's words, and the row's word or two.
    static func said(title: String, parts: [TaskPart]? = nil, item: AgentItem, left: Int) -> String {
        guard let label = label(item, parts: parts, busy: nil, reading: false, short: item.need > left) else { return title }
        return "“\(title)”: \(label.text)"
    }

    /// The line under the title: what the agent made.
    static func preview(_ item: AgentItem?, parts own: [TaskPart]? = nil) -> String? {
        guard let item else { return nil }
        let squeezed = { (s: String?) -> String? in
            let line = (s ?? "").split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            return line.isEmpty ? nil : line
        }
        switch item.kind {
        case .ask: return item.answer.map { "Your answer: \($0)" } ?? item.question
        case .letter, .web: return squeezed(item.body.text)
        case .parts:
            // Split: the next of the task's own parts.
            if let own, !own.isEmpty { return own.first { !$0.done }.map { "Next: \($0.title)" } }
            return squeezed(item.body.parts?.map(\.title).joined(separator: " · "))
        case .questions: return squeezed(item.body.items?.joined(separator: " · "))
        case .none: return nil
        }
    }

    /// What the field for a change suggests, by what is being changed.
    static func changePlaceholder(_ kind: AgentKind) -> String {
        switch kind {
        case .letter: "What should change? Shorter, more formal, add that…"
        case .parts: "What should change? Fewer parts, smaller parts, add one…"
        case .questions: "What should change? Fewer, more, add one…"
        default: ""
        }
    }

    /// What the page says of the morning, in words: its heading, and the line under it (once it ended or stopped).
    static func said(page: AgentDay, model: AgentModel) -> (head: String, sub: String?)? {
        guard !model.working, let run = page.run else { return nil }
        if run.endedAt != nil {
            return (endedHead(run.seen, run.started),
                    model.spent ? AgentModel.spentText(page.left) : "It took \(num(run.tokens)) of today’s \(num(page.limit)) tokens")
        }
        // Why the morning stopped half way: nothing to say when it stopped where the tokens ran out and they have started
        // over.
        let why: String? = page.left < page.need.morning ? AgentModel.spentText(page.left)
            : model.stopped == "limit" ? nil : AgentModel.trouble(model.stopped ?? "failed", left: page.left)
        return ("The agent stopped half way", why)
    }

    /// The morning's report, in a sentence: how many of the day's tasks the agent went through, and how many it started.
    static func endedHead(_ n: Int, _ k: Int) -> String {
        if n <= 1 { return k > 0 ? "This morning the agent started your task" : "This morning the agent went through your task" }
        return k > 0 ? "This morning the agent started \(num(k)) of your \(num(n)) tasks" : "This morning the agent went through your \(num(n)) tasks"
    }

    /// The first morning's lead, under the heading.
    static let lead = "Every morning, when you first open Hyperanchor, the agent goes through your tasks for the day and starts the ones it can: it drafts the letter, suggests parts for a big task, lists what to ask on a call. When it knows too little, it asks one question. It never sends, buys or books anything."

    /// The tokens left, at the end of the bar.
    static func tokensLeft(_ n: Int) -> String { n == 1 ? "1 token left" : "\(num(n)) tokens left" }
}
