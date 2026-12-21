import Foundation
import Observation
import UIKit

/*
 * The agent, for today (the web's useAgent.ts): its page (the settings, the morning, what it made, today's tokens) and
 * everything the person can ask of it. It lives with the app, not the page: the first open of the day goes through the
 * day by itself (when the person asked for every morning and allowed the AI), whatever page is on screen, and the sidebar
 * shows the agent at work and the questions that wait. A morning under way elsewhere (the web, another device, or one
 * this app left) is followed until it ends.
 */
@MainActor
@Observable
final class AgentModel {
    /// What the agent is doing with a result right now: making it from an answer, or changing it.
    enum Busy: Hashable { case answer, change }

    /// A task given to the agent, while it reads it (a new one isn't among the tasks yet).
    struct Giving: Hashable, Identifiable {
        let id: String
        let title: String
    }

    /// What the last request took from today's tokens (`key` tells one request from the next).
    struct Spend: Equatable {
        let n: Int
        let key = UUID()
    }

    /// What a change came to: the result as changed, a request that went through without changing it (a toast says
    /// why), or one that didn't go through.
    enum Changed {
        case item(AgentItem)
        case same
        case failed
    }

    /// Today's page, with the day it is for; nil until it has come.
    private(set) var loaded: (day: DayKey, page: AgentDay)?
    private var failedLoad = false
    /// This app's own morning: the tasks it goes through, while its answer streams in.
    private(set) var pass: [String]?
    /// Why the morning stopped half way, when this app saw it stop.
    private(set) var stopped: String?
    private(set) var busy: [String: Busy] = [:]
    /// Answers that didn't go through (offline, Claude busy): each stays in its field, ready to send again.
    private(set) var drafts: [String: String] = [:]
    private(set) var giving: [Giving] = []
    private(set) var spend: Spend?

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let account: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let today: @MainActor () -> DayKey
    @ObservationIgnored private let toaster: Toaster
    /// A task the agent added to the day (or the day's own, given again): into the task list.
    @ObservationIgnored var onTask: (TaskItem) -> Void = { _ in }
    /// The server no longer takes the token.
    @ObservationIgnored var onUnauthorized: () -> Void = {}

    init(backend: Backend, account: String, defaults: UserDefaults, toaster: Toaster, today: @escaping @MainActor () -> DayKey) {
        self.backend = backend
        self.account = account
        self.defaults = defaults
        self.toaster = toaster
        self.today = today
    }

    // MARK: What the page reads

    /// Today's page; nil until it has come.
    var page: AgentDay? {
        guard let loaded, loaded.day == today() else { return nil }
        return loaded.page
    }

    /// The page didn't load (and there is none to show).
    var failed: Bool { failedLoad && page == nil }

    /// The agent is going through the day, here or elsewhere.
    var working: Bool { pass != nil || page?.run?.working == true }

    /// Too few tokens left today to give the agent a task.
    var spent: Bool { page.map { $0.left < $0.need.task } ?? false }

    /// The agent's questions still waiting for the person, as their rows say: a task done or moved to another day since
    /// no longer asks; an answer kept for later waits for tokens, not for the person, until they start over.
    func asks(_ store: TaskStore) -> Int {
        guard let page else { return 0 }
        let day = today()
        return page.items.count { item in
            let task = store.task(item.taskId)
            return item.asksYou(left: page.left) && busy[item.taskId] == nil && (task.map { !$0.done && $0.date == day } ?? true)
        }
    }

    // MARK: Loading

    /// A read that was on its way when something newer arrived (an item, an answer) is dropped.
    @ObservationIgnored private var asked = 0
    /// A chance for the morning to start by itself: the app opened, or the person back in it (never the clock alone).
    @ObservationIgnored private var chance = true
    /// The day the morning started by itself (once a day).
    @ObservationIgnored private var tried: DayKey?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var resetWatch: Task<Void, Never>?

    func load() async {
        let day = today()
        asked += 1
        let n = asked
        let got = await call { [backend] in try await backend.agentDay(day) }
        guard n == asked else { return }
        switch got {
        case .success(let fresh):
            set(withUnsent(fresh), day: day)
            failedLoad = false
            // The server is there: what waited for it goes now.
            flush()
        case .failure(let problem):
            if problem.code != "signed_out" { failedLoad = true }
        }
    }

    /// Back in the app: what happened meanwhile (a morning elsewhere, tokens spent on the web), and a chance for the
    /// morning to start by itself.
    func becameActive() {
        chance = true
        Task { await load() }
    }

    private func set(_ page: AgentDay, day: DayKey) {
        loaded = (day, page)
        pageChanged()
    }

    private func update(_ change: (inout AgentDay) -> Void) {
        guard var now = loaded else { return }
        change(&now.page)
        loaded = now
        pageChanged()
    }

    /// What follows from the page as it is now (the web's effects on `page`): a morning or a request elsewhere is looked at
    /// again soon; an answer that waited for tokens goes once they cover it; the morning starts by itself, once a day;
    /// an app short of tokens looks again when they start over.
    private func pageChanged() {
        guard let page, let loaded else { return }
        let elsewhere = pass == nil && (page.run?.working == true || page.items.contains { $0.working && busy[$0.taskId] == nil })
        poll?.cancel()
        if elsewhere {
            poll = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(2500))
                guard !Task.isCancelled else { return }
                await self?.load()
            }
        }
        if page.ready, pass == nil, busy.isEmpty,
           let next = page.waiting.first(where: { $0.need <= page.left && sent[$0.taskId] != $0.answer }) {
            Task { _ = await answer(next.taskId, next.answer, quiet: true) }
        }
        if chance, UIApplication.shared.applicationState != .background {
            chance = false
            let day = loaded.day
            if tried != day, page.ready, page.auto, page.run == nil, page.need.morning > 0, page.left >= page.need.morning,
               AIConsent.shared.granted {
                Task {
                    if await run(quiet: true) == true { tried = day }
                }
            }
        }
        let short = page.left < page.need.task || page.waiting.contains { $0.need > page.left }
        resetWatch?.cancel()
        if short {
            let wait = min(Self.resetsAt().timeIntervalSinceNow + 5, 86_400)
            resetWatch = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(1, wait)))
                guard !Task.isCancelled else { return }
                await self?.load()
            }
        }
    }

    private func putItem(_ item: AgentItem, add: Bool = true) {
        asked += 1
        update { p in
            if let i = p.items.firstIndex(where: { $0.taskId == item.taskId }) {
                p.items[i] = item
            } else if add {
                p.items.append(item)
            }
        }
    }

    private func took(_ tokens: Int, left: Int) {
        update { $0.left = left }
        if tokens > 0 { spend = Spend(n: tokens) }
        AIOffer.shared.left(left)
    }

    // MARK: Requests

    /// A request to the agent: what came back, or what went wrong in the server's word (`offline` when nothing came
    /// back; `signed_out`, after which the app goes back to the sign-in screen).
    private func call<T: Sendable>(_ send: @escaping @Sendable () async throws -> T) async -> Result<T, AgentProblem> {
        do {
            return .success(try await send())
        } catch let problem as AgentProblem {
            return .failure(problem)
        } catch APIError.unauthorized {
            onUnauthorized()
            return .failure(AgentProblem("signed_out", status: 401))
        } catch APIError.offline {
            return .failure(.offline)
        } catch {
            return .failure(AgentProblem("failed", status: 500))
        }
    }

    /// One request at a time for each task, in order: an edit sent just before Undo lands before it.
    @ObservationIgnored private var queue: [String: Task<Void, Never>] = [:]

    private func inTurn<T: Sendable>(_ key: String, _ send: @escaping @MainActor () async -> T) async -> T {
        let before = queue[key]
        let next = Task { @MainActor () -> T in
            await before?.value
            return await send()
        }
        queue[key] = Task { _ = await next.value }
        return await next.value
    }

    /// Said as a toast, in the person's words (nothing when they were signed out).
    private func say(_ error: String) {
        if let text = Self.trouble(error, left: page?.left ?? 0) { toaster.show(text) }
    }

    /// Said to VoiceOver.
    func tell(_ text: String) {
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    // MARK: The morning

    /// The agent goes through the day: its answer comes task by task, and the rows fill in as it does. `quiet` (the
    /// morning starting by itself) says nothing when it can't start. True when it started (here, or before elsewhere);
    /// nil when this app's own request for it is on its way already.
    @ObservationIgnored private var running = false

    @discardableResult
    func run(quiet: Bool = false) async -> Bool? {
        let day = today()
        if running { return nil }
        guard loaded?.day == day, page != nil else { return false }
        running = true
        defer { running = false }
        stopped = nil
        let lang = AgentRules.lang
        let opened = await call { [backend] in try await backend.agentRun(day: day, lang: lang) }
        let stream: AsyncThrowingStream<AgentEvent, Error>
        switch opened {
        case .success(let s):
            stream = s
        case .failure(let problem):
            switch problem.code {
            case "signed_out":
                return false
            case "ran":
                // Done already, or under way elsewhere: the page shows it as it is.
                await load()
                return true
            case "empty":
                // Nothing open today; from now on it goes through every morning all the same.
                update { $0.auto = true }
                if !quiet { toaster.show("No open tasks today. The agent will go through your day every morning.") }
                return false
            default:
                if !quiet { say(problem.code) }
                if problem.code == "limit" { await load() }
                return false
            }
        }
        update { $0.auto = true }
        asked += 1
        tell("Going through your day…")
        var ended = false
        do {
            for try await event in stream {
                switch event {
                case .start(let tasks):
                    pass = tasks
                    // The morning is under way on the server: should its answer break off, the app goes on following it.
                    let at = TaskItem.timestamp()
                    update { p in
                        var now = p.run ?? AgentRun(day: day.description, startedAt: at, endedAt: nil, working: true, seen: 0, started: 0, tokens: 0)
                        now.working = true
                        p.run = now
                    }
                case .item(let item):
                    putItem(item)
                case .done(let run, let left):
                    ended = true
                    pass = nil
                    let before = page?.left ?? left
                    update { $0.run = run }
                    took(before - left, left: left)
                    if let page { tell(Self.closing(page: page, model: self)) }
                case .error(let error):
                    ended = true
                    pass = nil
                    stopped = error
                    await load()
                    if let page { tell(Self.closing(page: page, model: self)) }
                }
            }
        } catch {
            // The connection dropped: the morning goes on on the server, and the app follows it there.
        }
        if !ended {
            pass = nil
            await load()
        }
        return true
    }

    // MARK: Answers

    /// Answers on their way, or through, by task: each is sent once.
    @ObservationIgnored private var sent: [String: String] = [:]

    /// The person's answer to the agent's question: with it, the agent makes the thing itself (`quiet`: one that waited).
    @discardableResult
    func answer(_ taskId: String, _ words: String, quiet: Bool = false) async -> AgentItem? {
        sent[taskId] = words
        busy[taskId] = .answer
        let lang = AgentRules.lang
        let r = await inTurn(taskId) { [backend] in
            await self.call { try await backend.agentAnswer(taskId: taskId, answer: words, lang: lang) }
        }
        busy[taskId] = nil
        // Sent: it waits here no more (the next load says whether it still waits on the server).
        update { $0.waiting.removeAll { $0.taskId == taskId } }
        switch r {
        case .success(let got):
            // One that waited may be for a task of another day: it isn't on this page.
            putItem(got.item, add: !quiet)
            took(got.tokens, left: got.left)
            drafts[taskId] = nil
            return got.item
        case .failure(let problem):
            sent[taskId] = nil
            if let kept = problem.item { putItem(kept, add: !quiet) }
            // Kept for later (no tokens), or the task left to the person: the words are with the task. Anything else
            // (offline, Claude busy): they stay in the field, ready to send again.
            if problem.code != "limit" && problem.code != "refused" { drafts[taskId] = words }
            // Another device or an earlier tap is on it: its result comes.
            if problem.code == "working" { return nil }
            if problem.code == "limit" {
                // Too few tokens left: the answer waits on the server, and the agent picks it up once they start over.
                if !quiet {
                    let back = Self.backAt()
                    toaster.show(back.tomorrow ? "Saved. The agent picks it up tomorrow after \(back.time)." : "Saved. The agent picks it up after \(back.time).")
                }
                await load()
            } else if !quiet {
                say(problem.code)
            }
            return nil
        }
    }

    // MARK: Changes

    /// A change, in the person's own words, to what the agent made (`text`: the letter as they edited it).
    func change(_ taskId: String, words: String, text: String?) async -> Changed {
        busy[taskId] = .change
        let lang = AgentRules.lang
        let r = await inTurn(taskId) { [backend] in
            await self.call { try await backend.agentChange(taskId: taskId, words: words, text: text, lang: lang) }
        }
        busy[taskId] = nil
        switch r {
        case .failure(let problem):
            if let kept = problem.item { putItem(kept) }
            // Changed meanwhile, or being changed, elsewhere: the page shows it as it is.
            if problem.code == "changed" {
                toaster.show("It was changed elsewhere meanwhile. Try again.")
            } else if problem.code != "unchangeable" && problem.code != "working" {
                say(problem.code)
            }
            if problem.code == "limit" || (problem.item == nil && problem.code == "unchangeable") { await load() }
            return .failed
        case .success(let got):
            took(got.tokens, left: got.left)
            if let item = got.item {
                putItem(item)
                return .item(item)
            }
            if got.same == true {
                toaster.show("It already reads that way.")
            } else if let web = got.web {
                let link = AgentRules.claudeLink(web)
                if !link.cut {
                    toaster.show("That needs the web", action: "Open in Claude") { UIApplication.shared.open(link.url) }
                } else {
                    // Too long for a link: all of it is copied, then Claude opens with nothing asked yet, to paste it there.
                    toaster.show("That needs the web. Copy it, then paste it in Claude.", action: "Copy") { [toaster] in
                        UIPasteboard.general.string = web
                        Task { @MainActor in
                            // After the toast with Copy has gone.
                            try? await Task.sleep(for: .milliseconds(50))
                            toaster.show("Copied", action: "Open in Claude") { UIApplication.shared.open(AgentRules.claudeLink("").url) }
                        }
                    }
                }
            }
            return .same
        }
    }

    // MARK: A task given to the agent

    /// A task given to the agent (`id`: a new task's id, or the day's task with these words, for another go). The new
    /// task joins the day and the agent goes through it at once. What it made, or what went wrong (the server's word).
    func give(_ title: String, id: String) async -> Result<AgentItem, AgentProblem> {
        let day = today()
        giving.append(Giving(id: id, title: title))
        let lang = AgentRules.lang
        let r = await call { [backend] in try await backend.agentGive(day: day, title: title, id: id, lang: lang) }
        giving.removeAll { $0.id == id }
        switch r {
        case .success(let got):
            onTask(got.task)
            putItem(got.item)
            if let tokens = got.tokens, let left = got.left { took(tokens, left: left) }
            return .success(got.item)
        case .failure(let problem):
            // Added, but the agent couldn't go through it: the task stays. Another device or an earlier tap is on it: its
            // result comes.
            if let task = problem.task { onTask(task) }
            if let kept = problem.item { putItem(kept) }
            if problem.code == "done" {
                toaster.show("That one is already done.")
            } else if problem.code == "limit", problem.task != nil {
                // In the day, unread: it can be given to the agent again once the tokens start over.
                let back = Self.backAt()
                toaster.show(back.tomorrow ? "Added to today. Give it to the agent again tomorrow after \(back.time)."
                                           : "Added to today. Give it to the agent again after \(back.time).")
            } else if problem.code != "working" {
                say(problem.code)
            }
            if problem.code == "limit" || problem.code == "exists" { await load() }
            return .failure(problem)
        }
    }

    // MARK: The person's own edits, kept until the server has them

    /// What the person changed in a result, and in the settings, that the server hasn't confirmed yet: kept on this
    /// device for this account (the web keeps it in the browser), so a change made offline is sent once the network is
    /// back, or with the next load, even after the app was closed.
    struct Outbox: Codable, Equatable {
        struct Settings: Codable, Equatable {
            var auto: Bool?
            var notes: String?
            var isEmpty: Bool { auto == nil && notes == nil }
        }

        var items: [String: AgentEdit] = [:]
        var settings = Settings()
    }

    private static func outboxKey(_ account: String) -> String { "agentOutbox.\(account)" }
    private var outboxKey: String { Self.outboxKey(account) }

    /// The edits to results that still wait on this device go with the results (everything was erased).
    static func forget(account: String, defaults: UserDefaults) {
        defaults.removeObject(forKey: outboxKey(account))
    }

    private var outbox: Outbox {
        get { defaults.data(forKey: outboxKey).flatMap { try? JSONDecoder().decode(Outbox.self, from: $0) } ?? Outbox() }
        set {
            if newValue.items.isEmpty && newValue.settings.isEmpty {
                defaults.removeObject(forKey: outboxKey)
            } else if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: outboxKey)
            }
        }
    }

    /// An item with the person's edits on it.
    private static func edited(_ item: AgentItem, _ e: AgentEdit, at: String) -> AgentItem {
        var item = item
        if let text = e.text { item.body.text = text }
        if let ticks = e.ticks { item.ticks = ticks }
        if e.opened == true, item.openedAt == nil { item.openedAt = at }
        return item
    }

    /// The server's page with what the person changed on top (newer, still on its way).
    private func withUnsent(_ day: AgentDay) -> AgentDay {
        let u = outbox
        let at = TaskItem.timestamp()
        var day = day
        if let auto = u.settings.auto { day.auto = auto }
        if let notes = u.settings.notes { day.notes = notes }
        day.items = day.items.map { i in u.items[i.taskId].map { Self.edited(i, $0, at: at) } ?? i }
        return day
    }

    /// Changes that couldn't be saved yet are said once, until one goes through; trouble on the server is tried again soon.
    @ObservationIgnored private var told = false
    @ObservationIgnored private var retry: Task<Void, Never>?

    private func unsaved(_ status: Int) {
        if status == 401 { return }
        if status != 0 {
            retry?.cancel()
            retry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                self?.flush()
            }
        }
        if told { return }
        told = true
        toaster.show(status != 0 ? "Couldn’t save your changes. They’ll be sent again in a moment." : "You’re offline. Your changes will save when you’re back.")
    }

    /// Sends a task's edits that wait (all of them, as they are now), unless an earlier request took them.
    private func sendEdits(_ taskId: String) async {
        await inTurn(taskId) { [backend] in
            guard let edit = self.outbox.items[taskId] else { return }
            let r = await self.call { try await backend.agentEdit(taskId: taskId, change: edit) }
            if case .failure(let problem) = r, problem.later || problem.status == 401 { return self.unsaved(problem.status) }
            // Taken, or refused for good (the result is gone, or changed into something else elsewhere): it waits no
            // more, but what the person changed since stays.
            var u = self.outbox
            if var rest = u.items[taskId] {
                if edit.text != nil, rest.text == edit.text { rest.text = nil }
                if edit.ticks != nil, rest.ticks == edit.ticks { rest.ticks = nil }
                if edit.opened != nil { rest.opened = nil }
                u.items[taskId] = rest.isEmpty ? nil : rest
                self.outbox = u
            }
            switch r {
            case .success(let item):
                self.told = false
                // The edit is on the page already; what one more request about the item needs comes back with it.
                self.update { p in
                    if let i = p.items.firstIndex(where: { $0.taskId == taskId }) { p.items[i].need = item.need }
                }
            case .failure(let problem):
                if let kept = problem.item {
                    self.putItem(kept)
                } else if problem.status == 404 {
                    // Gone with its task.
                    self.update { $0.items.removeAll { $0.taskId == taskId } }
                } else {
                    self.say(problem.code)
                }
            }
        }
    }

    /// Sends the settings that wait, unless an earlier request took them.
    private func sendSettings() async {
        await inTurn("settings") { [backend] in
            let wanted = self.outbox.settings
            guard !wanted.isEmpty else { return }
            let r = await self.call { try await backend.agentSettings(auto: wanted.auto, notes: wanted.notes) }
            if case .failure(let problem) = r, problem.later || problem.status == 401 { return self.unsaved(problem.status) }
            var u = self.outbox
            if u.settings.auto == wanted.auto { u.settings.auto = nil }
            if u.settings.notes == wanted.notes { u.settings.notes = nil }
            self.outbox = u
            let rest = u.settings
            switch r {
            case .success(let settings):
                self.told = false
                self.update { p in
                    p.auto = rest.auto ?? settings.auto
                    p.notes = rest.notes ?? settings.notes
                }
                // The agent reads what it should know with every request: what each one needs follows.
                if wanted.notes != nil { await self.load() }
            case .failure(let problem):
                self.say(problem.code)
                await self.load()
            }
        }
    }

    /// Everything that waits for the server goes now.
    func flush() {
        let u = outbox
        for taskId in u.items.keys { Task { await sendEdits(taskId) } }
        if !u.settings.isEmpty { Task { await sendSettings() } }
    }

    /// What the person did with a result: its words edited, a call's questions ticked, the prompt opened in Claude (shown
    /// at once, and kept on this device until the server has it), or a step back or forward through its changes (shown as
    /// the server has it).
    func edit(_ taskId: String, _ change: AgentEdit) async {
        if let step = change.step {
            let r = await inTurn(taskId) { [backend] in
                await self.call { try await backend.agentEdit(taskId: taskId, change: AgentEdit(step: step)) }
            }
            switch r {
            case .success(let item): putItem(item)
            case .failure(let problem):
                if let kept = problem.item { putItem(kept) } else { say(problem.code) }
            }
            return
        }
        asked += 1
        let at = TaskItem.timestamp()
        update { p in
            if let i = p.items.firstIndex(where: { $0.taskId == taskId }) { p.items[i] = Self.edited(p.items[i], change, at: at) }
        }
        var u = outbox
        var e = u.items[taskId] ?? AgentEdit()
        if let text = change.text { e.text = text }
        if let ticks = change.ticks { e.ticks = ticks }
        if let opened = change.opened { e.opened = opened }
        u.items[taskId] = e
        outbox = u
        await sendEdits(taskId)
    }

    /// The agent's settings: every morning, and what it should know (kept on this device until the server has them).
    func settings(auto: Bool? = nil, notes: String? = nil) async {
        update { p in
            if let auto { p.auto = auto }
            if let notes { p.notes = notes }
        }
        var u = outbox
        if let auto { u.settings.auto = auto }
        if let notes { u.settings.notes = notes }
        outbox = u
        await sendSettings()
    }

    // MARK: Words

    /// When the day's tokens start over: midnight UTC, which is later today or tomorrow here.
    static func resetsAt(now: Date = .now) -> Date {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return utc.date(byAdding: .day, value: 1, to: utc.startOfDay(for: now)) ?? now
    }

    /// When the agent is back, on the person's own clock ("1:00 AM"), and whether that is tomorrow here.
    static func backAt(now: Date = .now) -> (time: String, tomorrow: Bool) {
        let at = resetsAt(now: now)
        return (UsageSummary.resetsAt(now: now), !Calendar.current.isDate(at, inSameDayAs: now))
    }

    /// Too few tokens left today, in a sentence: the agent is back when they start over.
    static func spentText(_ left: Int) -> String {
        let back = backAt()
        if left > 0 {
            return back.tomorrow ? "Not enough AI tokens left today. The agent is back tomorrow at \(back.time)."
                                 : "Not enough AI tokens left today. The agent is back at \(back.time)."
        }
        return back.tomorrow ? "That’s all of today’s AI tokens. The agent is back tomorrow at \(back.time)."
                             : "That’s all of today’s AI tokens. The agent is back at \(back.time)."
    }

    /// What went wrong, in the person's words (nothing to say when they were signed out).
    static func trouble(_ error: String, left: Int) -> String? {
        switch error {
        case "signed_out": nil
        case "offline": "You’re offline. Try again when you’re back."
        case "busy": "Claude is busy right now. Try again in a moment."
        case "limit": spentText(left)
        case "refused": "Claude can’t help with this one."
        case "not_configured": "The agent isn’t available on this server."
        default: "Something went wrong on our side. Try again in a moment."
        }
    }

    /// The morning's report, as the page's heading and the line under it say it (for VoiceOver as it ends).
    static func closing(page: AgentDay, model: AgentModel) -> String {
        guard let said = AgentWords.said(page: page, model: model) else { return "" }
        return [said.head, said.sub].compactMap { $0 }.joined(separator: ". ")
    }
}
