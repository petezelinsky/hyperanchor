import SwiftUI

/// The agent (the web's useAgent.ts): the person says what they want planned, and what it would put on which day comes to its page
/// as it decides on it. None of that is in the days yet: the person adds it, or a part of it, or doesn't (`add`, `decline`). What is
/// added goes through the same store as anything done by hand, so it is there offline, on every page and in Undo. It lives with the
/// app, not with its page: a plan goes on, and waits to be decided on, while the person looks at another one.
@MainActor
@Observable
final class Planner {
    /// One thing that was done for a wish, with what it takes to put it back.
    enum Step: Codable, Equatable {
        /// `step`: the goal's step on offer it took; `rested`: and with it the goal rests for today.
        case added(id: String, title: String, day: DayKey, step: GoalStep?, rested: Bool)
        case moved(id: String, from: DayKey, to: DayKey)
        case renamed(id: String, was: String, now: String)
        case sized(id: String, was: TaskSize?, by: SizeBy?, now: TaskSize)
        case removed(TaskItem)
        case remembered(was: String, now: String)
    }

    /// A wish it answered: its words, the agent's sentence, and, once the person has added what came of it, the days that is on and
    /// everything that was done.
    struct Run: Codable, Identifiable, Equatable {
        var id = UUID()
        var words: String
        /// The words as the person wrote them; nil: a line or a word was tapped.
        var written: String?
        var said = ""
        var days: [DayKey] = []
        var steps: [Step] = []
        /// What the person said no to, by its title.
        var refused: [String]?
        /// It brought words alone, and what the page holds is of the one before it.
        var aside: Bool?
        /// Its sentence is about more than was added of it, or about a part of what stands on the page.
        var partly: Bool?
        /// Its sentence is what was asked for, and the plan comes of it.
        var deep: Bool?

        /// The tasks it brought or changed, in its order.
        var tasks: [String] {
            var seen: Set<String> = []
            return steps.compactMap {
                switch $0 {
                case .added(let id, _, _, _, _), .moved(let id, _, _), .renamed(let id, _, _), .sized(let id, _, _, _): seen.insert(id).inserted ? id : nil
                case .removed, .remembered: nil
                }
            }
        }

        /// As the next one tells it to the agent, with what the person doesn't want of it. (No longer than the server takes it.)
        func told(without left: [String] = []) -> AgentWish.Earlier {
            let no = (refused ?? []) + left
            var said = said + (no.isEmpty ? "" : "\(said.isEmpty ? "" : " ")(Not wanted: \(no.joined(separator: "; ")))")
            while said.utf16.count > AgentLimits.said { said.removeLast() }
            return .init(words: words, said: said, added: steps.compactMap { if case .added(let id, _, _, _, _) = $0 { id } else { nil } },
                  moved: steps.compactMap { if case .moved(let id, let from, _) = $0 { .init(id: id, from: from) } else { nil } })
        }
    }

    /// What is asked of it: the words, and whether the person wrote them.
    struct Ask: Equatable {
        var words: String
        var written: String?
        /// It is said to the plan on the page. (So are words that name no day.)
        var follows = false
        /// The same as the phone can do it by itself, for when Claude doesn't answer (nil: it can't).
        var own: OwnPlan.Ask?
        /// It asks what they don't see for themselves: the agent's sentence is the answer.
        var deep = false
    }

    /// The wish being carried out: the day it writes (none while it reads them all) and how many tasks are still to come to each.
    struct Doing: Equatable {
        var day: DayKey?
        var coming: [DayKey: Int] = [:]
        /// It takes tasks to other days.
        var moves = false
    }

    /// Why the last wish wasn't carried out, or not to its end.
    struct Trouble: Equatable {
        var failure: AIFailure
        var halfway: Bool
    }

    /// What it goes by, as the server last said; nil until then.
    private(set) var about: AgentAbout?
    /// Today's wishes, the latest last: the next one goes by them.
    private(set) var runs: [Run] = []
    /// What it would do, and the person hasn't decided on. It waits on the page, whatever else they look at.
    private(set) var offers: [AgentOffer] = []
    private(set) var doing: Doing?
    private(set) var trouble: Trouble?
    /// The wish on its page; nil: the page is ready for a new one.
    private(set) var front: UUID?
    /// The tasks its page shows: those the wish brought or changed, and, where it only goes on from the plan before it ("Not the gym"),
    /// that plan's.
    private(set) var shown: [String] = []
    /// What it has noticed by itself, the most pressing first: the first of them is on its page.
    private(set) var findings: [Finding] = []
    /// It has looked (whether there was anything to it or not).
    private(set) var noticed = false
    /// It was stopped in the middle of the one on the page.
    private(set) var stopped = false
    /// The words in its line: they outlive the page, and come back to it with Undo.
    var draft = ""
    /// What it keeps to is open on its page (the button for that stands in the page's bar).
    var showsRules = false

    /// Its page is on screen: what it offers comes one after another there, and it needs no message to say that it is done.
    @ObservationIgnored var open: () -> Bool = { false }
    /// Asks the person whether the AI may be used (`goOn` once it may).
    @ObservationIgnored var askAI: () -> Void = {}
    @ObservationIgnored var showPage: @MainActor () -> Void = {}
    @ObservationIgnored var onUnauthorized: () -> Void = {}

    @ObservationIgnored private let backend: Backend
    @ObservationIgnored private let store: TaskStore
    @ObservationIgnored private let goals: GoalStore
    @ObservationIgnored private let habits: HabitStore
    @ObservationIgnored private let clock: TodayClock
    @ObservationIgnored private let prefs: Preferences
    @ObservationIgnored private let toaster: Toaster
    @ObservationIgnored private let account: String
    /// nil: nothing is kept on the device (the demo).
    @ObservationIgnored private let defaults: UserDefaults?
    /// The day the wishes are of: a new one starts afresh.
    @ObservationIgnored private var day: DayKey
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var held: Ask?
    @ObservationIgnored private var last: Ask?
    /// The wishes the one on the page goes on from, with what the page showed for each: Undo comes back to them.
    @ObservationIgnored private var earlier: [(run: UUID, shown: [String])] = []
    /// When it last refused to answer (not for being busy).
    @ObservationIgnored private var refused: ContinuousClock.Instant?
    @ObservationIgnored private var noticing: Task<Void, Never>?
    /// What it isn't to speak of for now, by the finding.
    @ObservationIgnored private var hushed: [String: Hush] = [:]
    /// The way back for each wish, as the app's own Undo keeps it.
    @ObservationIgnored private var undos: [UUID: TaskStore.UndoStep] = [:]

    init(backend: Backend, account: String, store: TaskStore, goals: GoalStore, habits: HabitStore, clock: TodayClock, prefs: Preferences, toaster: Toaster,
         defaults: UserDefaults?) {
        (self.backend, self.account, self.store, self.goals, self.habits) = (backend, account, store, goals, habits)
        (self.clock, self.prefs, self.toaster, self.defaults) = (clock, prefs, toaster, defaults)
        day = clock.today
        met = defaults?.bool(forKey: Self.metKey(account)) == true
        hushed = (defaults?.data(forKey: Self.hushKey(account))).flatMap { try? JSONDecoder().decode([String: Hush].self, from: $0) } ?? [:]
        bringBack()
        met = met || runs.contains { !$0.steps.isEmpty }
    }

    var working: Bool { doing != nil }
    /// The wish on the page.
    var run: Run? { front.flatMap { id in runs.first { $0.id == id } } }
    /// That can be taken back.
    var canUndo: Bool { !working && offers.isEmpty && run?.steps.isEmpty == false }
    /// None of its tokens are left today.
    var spent: Bool { about?.spent == true }
    /// The person has planned something with it before (on this device).
    private(set) var met = false

    // MARK: - What it goes by

    /// Its page opens, or is come back to.
    func look() async {
        turnDay()
        do {
            let now = try await backend.agentAbout(today: clock.today)
            guard !Task.isCancelled else { return }
            about = now
            if !now.spent, trouble?.failure == .limit { trouble = nil }
        } catch APIError.unauthorized {
            onUnauthorized()
        } catch {}
    }

    /// (What waits to be decided on waits past midnight as well.)
    private func turnDay() {
        guard day != clock.today, !working, offers.isEmpty else { return }
        day = clock.today
        clear()
        bringBack()
    }

    /// The one day the words name, if they do.
    func meant(_ words: String) -> DayKey? {
        let days = names(words) ? AgentReading.read(words, now).days : []
        return days.count == 1 ? days[0] : nil
    }

    /// The words name a day, or several.
    func names(_ words: String) -> Bool { AgentReading.names(words, now) }

    /// How words are read: on the person's own calendar, after what is on the page.
    private var now: AgentReading.Now {
        .init(today: clock.today, weekStart: prefs.weekStart, late: clock.hour >= AgentLimits.evening, last: offers.isEmpty ? runs.last?.days ?? [] : Set(offers.map(\.day)).sorted())
    }

    // MARK: - What it notices

    /// Put off, or done with for now: until when, and how often it was put off.
    private struct Hush: Codable {
        var until: DayKey
        var times: Int
        /// The day it was answered.
        var on: DayKey
    }

    /// So many are answered in a day, and then it is enough: the page is calm.
    private static let enough = 5

    /// Looks through the person's tasks and goals, here on the phone. What stands on its page stays there as long as there is something to it.
    func notice() {
        let today = clock.today
        guard hushed.values.count(where: { $0.on == today }) < Self.enough else {
            noticing?.cancel()
            return animated(Motion.settle) { (findings, noticed) = ([], true) }
        }
        let look = Findings(today: today, hour: clock.hour, tasks: Array(store.tasks.values), goals: goals.active, steps: goals.steps,
                            hushed: Set(hushed.filter { $0.value.until > today }.keys),
                            answered: Set(hushed.filter { $0.value.on == today }.keys.map { String($0.drop { $0 != ":" }.dropFirst()) }))
        #if DEBUG
        // (`-finding climbs`: a picture of one kind.)
        let only = UserDefaults.standard.string(forKey: "finding").flatMap(Finding.Kind.init)
        #else
        let only: Finding.Kind? = nil
        #endif
        noticing?.cancel()
        noticing = Task {
            var found = await Task.detached(priority: .userInitiated) { look.all(only: only) }.value
            guard !Task.isCancelled else { return }
            if let now = findings.first, let at = found.firstIndex(where: { $0.id == now.id }) {
                // (With what the person has left out of it.)
                var same = found.remove(at: at)
                for i in same.does.indices where now.does.contains(where: { $0.title == same.does[i].title && !$0.on }) { same.does[i].on = false }
                found.insert(same, at: 0)
            }
            animated(Motion.settle) { (findings, noticed) = (found, true) }
        }
    }

    /// Does what it has offered by itself. The way back is there for a moment, and in Undo.
    func take(_ finding: Finding) {
        guard let finding = findings.first(where: { $0.id == finding.id }) else { return }
        let steps = finding.does.filter(\.on).enumerated().flatMap { carry($1, place: $0) }
        guard !steps.isEmpty else { return }
        used()
        let step = store.remember(tr("Plan undone")) { [weak self] in
            guard let self, putBack(steps) else { return false }
            hushed[finding.id] = nil
            notice()
            return true
        }
        toaster.show(finding.done, action: tr("Undo")) { [weak self] in animated(Motion.settle) { _ = self?.store.undo(step) } }
    }

    /// One of the tasks it offers is meant, or not.
    func toggle(_ offer: String, of finding: String) {
        guard let i = findings.firstIndex(where: { $0.id == finding }), let k = findings[i].does.firstIndex(where: { $0.id == offer }) else { return }
        findings[i].does[k].on.toggle()
    }

    /// It is done with, for today; or put off for some days, for longer each time.
    func leave(_ finding: Finding, taken: Bool) {
        let times = taken ? 0 : (hushed[finding.id]?.times ?? 0) + 1
        let days = taken || finding.kind == .first || finding.kind == .free ? 1 : [3, 7, 30][min(times, 3) - 1]
        hushed[finding.id] = Hush(until: clock.today.adding(days: days), times: times, on: clock.today)
        hushed = hushed.filter { $0.value.until > clock.today.adding(days: -60) }
        if let data = try? JSONEncoder().encode(hushed) { defaults?.set(data, forKey: Self.hushKey(account)) }
        findings.removeAll { $0.id == finding.id }
        if hushed.values.count(where: { $0.on == clock.today }) >= Self.enough { findings = [] }
    }

    // MARK: - A wish

    /// Asks it. The person has allowed the AI first, or is asked now, and it goes on from there (`goOn`).
    func hear(_ ask: Ask) {
        guard !working else { return }
        guard AIConsent.shared.granted, !AIConsent.shared.agentUnasked else {
            held = ask
            return askAI()
        }
        go(ask)
    }

    /// The AI is allowed: what was asked goes on.
    func goOn() {
        guard let ask = held else { return }
        held = nil
        animated(Motion.settle) { go(ask) }
    }

    /// The last one once more.
    func again() {
        if let last { hear(last) }
    }

    private func go(_ ask: Ask) {
        guard !working else { return }
        turnDay()
        let left = offers.filter { !$0.on }.map(\.title)
        let before = runs.suffix(AgentLimits.before).map { $0.told(without: $0.id == front ? left : []) }
        // (What is only offered stays on the page, whatever is said next.)
        if let front, !offers.isEmpty || (!shown.isEmpty && (ask.follows || !names(ask.words))) { earlier.append((front, shown)) } else { (earlier, shown) = ([], []) }
        (last, held, trouble, stopped, showsRules, draft) = (ask, nil, nil, false, false, "")
        doing = Doing()
        let run = Run(words: ask.words, written: ask.written, deep: ask.deep ? true : nil)
        front = run.id
        work = Task { await carryOut(ask, run, before) }
    }

    /// It stops where it is: what has come so far can be added; with nothing there, the words are back in the line.
    func stop() { work?.cancel() }

    /// The last wish is done with, and the page is ready for something new, unless there is something to decide on.
    func settle() {
        guard !working else { return }
        if offers.isEmpty { clear() } else { (trouble, stopped) = (nil, false) }
    }

    private func clear() { (front, trouble, stopped, shown, earlier) = (nil, nil, false, [], []) }

    /// The wish on the page came to nothing, or was taken back: the page is where it was before it. (A wish whose offers are gone has
    /// nothing to show any more.)
    private func back() {
        (trouble, stopped) = (nil, false)
        while let was = earlier.popLast() {
            guard let run = runs.first(where: { $0.id == was.run }), !run.steps.isEmpty || !offers.isEmpty else { continue }
            return (front, shown) = (was.run, was.shown)
        }
        (front, shown) = (nil, [])
    }

    /// How long after one task the next one comes: at its ease, and at the quickest, when many wait.
    private static let ease = 0.2, quick = 0.05
    /// How many wishes are kept to go by.
    private static let keep = 10

    private func carryOut(_ ask: Ask, _ start: Run, _ before: [AgentWish.Earlier]) async {
        var run = start
        // (Said to what is only offered yet: the server doesn't know of that, so it goes along with the words.)
        let open = offers.filter(\.on), anew = redoes(ask), reads = now
        /// The offers this answer is about.
        var came: Set<String> = []
        var failure: AIFailure? = .failed // unless it says that it is done
        var ready = 0, waits = ContinuousClock.now, events = 0, detail = ""
        let today = clock.today, began = ContinuousClock.now
        /// Puts one thing it decided before the person.
        func take(_ event: AgentEvent) async {
            // (How many in a row were there already.)
            ready = .now - waits < .milliseconds(10) ? ready + 1 : 0
            events += 1
            defer { waits = .now }
            switch event {
            case .day(let day, let count):
                animated(Motion.settle) {
                    doing?.day = day
                    doing?.coming[day] = count
                }
            case .say(let text):
                run.said = text
                animated(Motion.settle) { doing?.coming = [:] }
            case .notes(let notes):
                // (What it is to remember, it was told to.)
                guard let was = about?.notes else { return }
                about?.notes = notes
                run.steps.append(.remembered(was: was, now: notes))
                put(run)
            case .done(let left):
                failure = nil
                self.about?.left = left
            case .error(let word, let left):
                failure = AIFailure(rawValue: word) ?? .failed
                detail = "said \(word)"
                if let left { self.about?.left = left }
            default:
                let there = animated(Motion.out(Tokens.Motion.move)) { () -> Bool in
                    guard let id = offer(event, anew: anew, came) else { return false }
                    if case .add(let task, _) = event { self.came(task.date) }
                    if case .move(_, let to) = event {
                        self.came(to)
                        doing?.moves = true
                    }
                    came.insert(id)
                    put(run)
                    return true
                }
                guard there, self.open() else { return }
                Haptics.select()
                // One after another, so that one sees them come; the quicker, the more of them wait.
                try? await Task.sleep(for: .seconds(max(Self.quick, Self.ease / (1 + Double(ready) / 4))))
            }
        }
        await saved()
        // What the phone can do by itself it does at once, where the agent has just refused to answer: it will hardly be back in a minute.
        let mute = refused.map { .now - $0 < .seconds(300) } ?? false
        var own = false
        func alone() async -> Bool {
            guard came.isEmpty, run.steps.isEmpty, !Task.isCancelled else { return false }
            if anew, let put = putRight(ask.words) {
                (own, failure, came) = (true, nil, put)
                run.said = runs.last?.said ?? ""
            } else if !anew, let wish = ask.own ?? (ask.follows ? nil : OwnPlan.Ask.read(ask.words, reads, goals: goals.active)), let plan = await ownPlan(wish) {
                (own, failure) = (true, nil)
                for event in plan where !Task.isCancelled { await take(event) }
            }
            return own
        }
        if mute { _ = await alone() }
        // (Busy for a moment, it is asked once more before anything is said about it.)
        for again in [false, true] where !own {
            (failure, detail) = (.failed, "")
            do {
                let now = DayKey.calendar.dateComponents([.hour, .minute], from: .now)
                let wish = AgentWish(words: ask.words, today: today, time: String(format: "%02d:%02d", clock.hour, now.minute ?? 0), weekStart: prefs.weekStart,
                                     before: before, open: open, anew: anew)
                for try await event in try await backend.agentPlan(wish) { await take(event) }
            } catch APIError.unauthorized {
                (doing, work, draft) = (nil, nil, ask.written ?? "")
                return onUnauthorized()
            } catch let trouble as AgentTrouble {
                (failure, detail) = (trouble.failure, trouble.detail)
                if let left = trouble.left { self.about?.left = left }
            } catch {
                failure = store.isOnline ? .failed : .offline
            }
            guard !again, failure == .busy, came.isEmpty, run.steps.isEmpty, !Task.isCancelled, .now - began < .seconds(20) else { break }
            try? await Task.sleep(for: .seconds(1.2))
        }
        // What is asked for with a tap the phone can do by itself, and the same in simple words.
        if !own, !Task.isCancelled { refused = failure == .failed ? .now : nil }
        if !own, let trouble = failure, trouble != .refused {
            if await alone() { AgentTrace.note(.init(at: .now, seconds: (ContinuousClock.now - began) / .seconds(1), end: trouble.rawValue, detail: detail, events: events, own: true)) }
        }
        if !own, !Task.isCancelled {
            AgentTrace.note(.init(at: .now, seconds: (ContinuousClock.now - began) / .seconds(1), end: failure?.rawValue ?? "done", detail: detail, events: events, own: false))
        }

        let stopped = Task.isCancelled, did = !came.isEmpty || !run.steps.isEmpty
        if stopped { failure = nil }
        animated(Motion.out(Tokens.Motion.base)) {
            // (Put right, the plan is what the answer says, and the rest of it goes. What they had left out stays unwanted.)
            if anew, !stopped, failure == nil, !came.isEmpty {
                run.refused = offers.filter { !$0.on && !came.contains($0.id) }.map(\.title)
                offers.removeAll { !came.contains($0.id) }
            }
            if did || (!run.said.isEmpty && failure == nil) {
                if came.isEmpty, !offers.isEmpty { run.aside = true }
                if !came.isEmpty, offers.contains(where: { !came.contains($0.id) }) { run.partly = true }
                put(run)
                // (An answer stands alone, unless there is something to decide on.)
                if !did, offers.isEmpty { shown = [] }
            } else {
                runs.removeAll { $0.id == run.id }
                back()
            }
            self.stopped = stopped && did
            trouble = failure.map { Trouble(failure: $0, halfway: did) }
            (doing, work) = (nil, nil)
        }
        if !run.steps.isEmpty { done(run) }
        save()
        // Answered, the line is free for the next wish; otherwise the words are back in it, to be sent again or put another way.
        if failure != nil || stopped, let written = ask.written { draft = written }
        guard !stopped else { return }
        if failure == nil { Haptics.add() } else { Haptics.warning() }
        if self.open() {
            let words = failure.map { AgentReply.trouble($0) }.map { "\($0.title). \($0.note)" } ?? (run.said.isEmpty ? tr("The plan is ready.") : run.said)
            UIAccessibility.post(notification: .announcement, argument: words)
        } else {
            // (On another page: that there is something to decide on; or what came of it in a few words, as its own page has it for a title.)
            let reply = AgentReply(run, offers: offers, trouble: trouble, stopped: false, before: runs.filter { $0.id != run.id }, store: store, today: clock.today)
            let waits = !came.isEmpty && trouble == nil
            toaster.show(waits ? tr("The plan is ready") : reply?.title ?? tr("The plan is ready"), action: tr("Show"), perform: showPage)
        }
    }

    // MARK: - What it offers

    /// One thing it would do comes before the person. The id of what it is about; nil: there is nothing to it. `anew`: the plan that is
    /// offered comes once more, put right; `came`: what has come of it already.
    private func offer(_ event: AgentEvent, anew: Bool, _ came: Set<String>) -> String? {
        switch event {
        case .add(var new, let stepId):
            if !prefs.sizeGuesses { new.size = nil }
            // (What stands there already stays in its place.)
            let same = offers.indices.filter { offers[$0].kind == .new && !came.contains(offers[$0].id) && offers[$0].title.lowercased() == new.title.lowercased() }
            if let i = same.first(where: { offers[$0].day == new.date }) ?? (anew ? same.first : nil) {
                (offers[i].day, offers[i].on) = (new.date, true)
                return offers[i].id
            }
            let one = AgentOffer(new, stepId: stepId)
            offers.append(one)
            return one.id
        case .move(let task, let day): return offer(task, anew: anew && !came.contains(task.id)) { $0.day = day }
        case .change(let task, let title, let size):
            return offer(task, anew: anew && !came.contains(task.id)) {
                if let title { $0.title = title }
                if let size { $0.size = size }
            }
        case .remove(let task): return offer(task, anew: anew && !came.contains(task.id)) { $0.goes = true }
        default: return nil
        }
    }

    /// The same about a task that is there: all that is to become of it stands on one card.
    private func offer(_ task: TaskItem, anew: Bool, _ how: (inout AgentOffer) -> Void) -> String? {
        store.absorb(task)
        let i = offers.firstIndex { $0.id == task.id }, now = AgentOffer(store.task(task.id) ?? task)
        var one = i.map { anew ? now : offers[$0] } ?? now
        how(&one)
        one.on = true
        guard !one.idle else {
            offers.removeAll { $0.id == task.id }
            return nil
        }
        if let i { offers[i] = one } else { offers.append(one) }
        return one.id
    }

    /// Said to what is only offered yet, the words are about all of it, unless they ask for something besides it: one more, or a day it
    /// has nothing for.
    private func redoes(_ ask: Ask) -> Bool {
        guard !offers.isEmpty, ask.own == nil else { return false }
        let said = ask.words.lowercased()
        func has(_ parts: String...) -> Bool { parts.contains(where: said.contains) }
        if has("more", "another", "also", "add ", "ещё", "еще", "добав", "также", "jeszcze", "dodaj", "też", "яшчэ", "дадай", "таксама") { return false }
        return !names(ask.words) || Set(offers.map(\.day)).isSuperset(of: AgentReading.read(ask.words, now).days) || has("instead", "not ", "without", "only", "move", "вместо", "лучше", "не ", "без ", "только", "перенес", "zamiast", "lepiej", "nie ", "bez ", "tylko",
                                        "przenieś", "замест", "лепш", "толькі", "перанес")
    }

    /// The simplest of that the phone can do by itself: "Lighter" leaves out half of each day, "On Monday" puts it all there. What the plan
    /// is then; nil: that needs Claude.
    private func putRight(_ words: String) -> Set<String>? {
        let said = words.lowercased(), on = offers.filter(\.on)
        if let day = meant(words), day >= clock.today, on.contains(where: { $0.day != day }) {
            animated(Motion.settle) { shift(to: day) }
        } else if on.count > 1, ["lighter", "less", "fewer", "полегче", "легче", "меньше", "lżej", "mniej", "лягч", "менш"].contains(where: said.contains) {
            var out = Set(Dictionary(grouping: on, by: \.day).values.flatMap { $0.suffix($0.count / 2) }.map(\.id))
            // (One a day: every other day.)
            if out.isEmpty { out = Set(on.sorted { $0.day < $1.day }.enumerated().filter { $0.offset % 2 == 1 }.map(\.element.id)) }
            animated(Motion.settle) { for i in offers.indices where out.contains(offers[i].id) { offers[i].on = false } }
        } else { return nil }
        return Set(offers.map(\.id))
    }

    /// It is meant, or not.
    func toggle(_ id: String) {
        guard let i = offers.firstIndex(where: { $0.id == id }) else { return }
        offers[i].on.toggle()
        save()
    }

    /// All of it on another day instead.
    private func shift(to day: DayKey) {
        for i in offers.indices where offers[i].kind == .new || offers[i].kind == .move { offers[i].day = day }
        // (A task that stood on that day stays there.)
        offers.removeAll(where: \.idle)
    }

    /// What is chosen goes into the days, in one step for Undo. What was left out is done with.
    func add() {
        let chosen = offers.filter(\.on)
        guard !working, !chosen.isEmpty else { return }
        // (They came of the wish before, where the last one brought words alone.)
        while run?.aside == true, !earlier.isEmpty { back() }
        guard var run else { return }
        if run.aside == true { (run.aside, run.said) = (nil, "") }
        if chosen.count < offers.count {
            run.refused = (run.refused ?? []) + offers.filter { !$0.on }.map(\.title)
            run.partly = true
        }
        run.steps += chosen.enumerated().flatMap { carry($1, place: $0) }
        run.days = Set(run.steps.compactMap { step -> DayKey? in
            switch step {
            case .added(_, _, let day, _, _), .moved(_, _, let day): day
            case .removed(let task): task.date
            case .renamed(let id, _, _), .sized(let id, _, _, _): store.task(id)?.date
            case .remembered: nil
            }
        }).filter { $0 >= clock.today }.sorted()
        (offers, trouble, stopped) = ([], nil, false)
        shown += run.tasks.filter { !shown.contains($0) }
        put(run)
        // (All of it was done, or gone, meanwhile.)
        if run.steps.isEmpty { back() } else { done(run) }
        save()
    }

    /// None of it. The way back is there for a moment, and in Undo.
    func decline() {
        guard !working, !offers.isEmpty, let front else { return }
        let was = (offers: offers, front: front, runs: runs, shown: shown, earlier: earlier)
        if var run = runs.first(where: { $0.id == front }) {
            run.refused = (run.refused ?? []) + offers.map(\.title)
            put(run)
        }
        offers = []
        // (What it was told to remember with it stays.)
        if run?.steps.isEmpty != false { back() }
        save()
        let step = store.remember(tr("Plan brought back")) { [weak self] in
            guard let self, !working, offers.isEmpty else { return false }
            (offers, self.front, runs, shown, earlier, trouble, stopped) = (was.offers, was.front, was.runs, was.shown, was.earlier, nil, false)
            save()
            return true
        }
        toaster.show(tr("Plan dismissed"), action: tr("Undo")) { [weak self] in animated(Motion.settle) { _ = self?.store.undo(step) } }
    }

    /// A wish has changed something: there is a way back, and the person has planned with it.
    private func done(_ run: Run) {
        used()
        undos[run.id] = store.remember(tr("Plan undone")) { [weak self] in self?.takeBack(run.id) ?? false }
    }

    private func used() {
        met = true
        defaults?.set(true, forKey: Self.metKey(account))
        FirstSteps.shared.did(.agent)
    }

    /// What was tapped, worked out on the phone (`OwnPlan`); nil: there is nothing to go by.
    private func ownPlan(_ ask: OwnPlan.Ask) async -> [AgentEvent]? {
        let today = clock.today
        var habits: [DayKey: DayHabits] = [:], days: [DayKey] = []
        if case .plan(let on) = ask { days = on }
        if case .more(let on) = ask { days = on }
        if !days.isEmpty {
            // (The person's rhythm is counted by the server, without Claude; with no connection, from the tasks at hand.)
            let past = store.tasks.values.map { Suggest.Past(title: $0.title, date: $0.date, done: $0.done, goalId: $0.goalId) }
            for day in days {
                habits[day] = (try? await backend.habits(for: day, today: today))
                    ?? DayHabits(habits: Suggest.habitsFor(day, today: today, past: past), usual: Suggest.usualDay(today, past: past))
            }
        }
        let open = Set(goals.goals.filter { !$0.reached }.map(\.id))
        // (What stands offered counts as if it were there.)
        let offered = Dictionary(uniqueKeysWithValues: offers.filter(\.on).map { ($0.id, $0) })
        let all = store.tasks.values.filter { offered[$0.id] == nil } + offered.values.filter { !$0.goes }.map(\.after)
        var plan = OwnPlan(today: today, evening: clock.hour >= AgentLimits.evening,
                           ahead: all.filter { $0.date >= today }, left: store.openBefore(today).filter { offered[$0.id] == nil },
                           steps: goals.steps.filter { step in open.contains(step.goalId) && !offers.contains { $0.stepId == step.id } },
                           goals: goals.active.filter { store.run(ofGoal: $0.id) == nil }, habits: habits,
                           refused: Set((runs.flatMap { $0.refused ?? [] } + offers.filter { !$0.on }.map(\.title)).map(Suggest.habitKey)))
        let says = tr("AI didn’t answer. This comes from your own days.")
        if let events = plan.events(for: ask, says: says) { return events }
        // (With nothing else to go by, it may be what they said no to before.)
        plan.refused = []
        return plan.events(for: ask, says: says)
    }

    /// One of those still to come to a day is there.
    private func came(_ day: DayKey) {
        guard var now = doing, let left = now.coming[day] else { return }
        now.coming[day] = left > 1 ? left - 1 : nil
        doing = now
    }

    /// A wish waits for changes made just before it to be saved, as the agent reads the days on the server: until none was for
    /// three seconds.
    private func saved() async {
        var left = 0, since = ContinuousClock.now
        while store.pendingCount > 0, store.trouble == nil, .now - since < .seconds(3), !Task.isCancelled {
            if left != store.pendingCount { (left, since) = (store.pendingCount, .now) }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Does one thing that was chosen, and says how to put it back.
    private func carry(_ one: AgentOffer, place: Int) -> [Step] {
        let today = clock.today
        // (Offered yesterday for that day, it is for this one.)
        let day = max(one.day, today)
        guard let was = one.task else {
            let step = one.stepId.flatMap { id in goals.steps.first { $0.id == id } }
            // (Taken up on another page meanwhile.)
            if one.stepId != nil, step == nil, store.tasks.values.contains(where: { !$0.done && $0.date >= today && $0.goalId == one.goalId && $0.title == one.title }) { return [] }
            // (At the end of its day, one after another.)
            let task = store.create(id: one.id, title: one.title, date: day, position: (Date.now.timeIntervalSince1970 * 1000).rounded() + Double(place),
                                    goalId: one.goalId, size: one.size, sizeBy: .ai, stepId: one.stepId)
            if let step { goals.take(step) }
            let rested = step != nil && day == today
            if rested, let step { habits.rest(step.goalId, today: today, true) }
            return [.added(id: task.id, title: one.title, day: day, step: step, rested: rested)]
        }
        // (Done, or gone, meanwhile: it is left as it is.)
        guard let task = store.task(one.id), !task.done else { return [] }
        if one.goes { return [.removed(store.remove(task.id) ?? task)] }
        var steps: [Step] = []
        if one.title != was.title {
            store.edit(task.id, TaskPatch(title: one.title))
            steps.append(.renamed(id: task.id, was: task.title, now: one.title))
        }
        if let size = one.size, size != was.size {
            store.edit(task.id, TaskPatch(size: .to(size, by: .ai)))
            steps.append(.sized(id: task.id, was: task.size, by: task.sizeBy, now: size))
        }
        if one.day != was.date, task.date != day {
            store.move(task.id, to: day)
            steps.append(.moved(id: task.id, from: task.date, to: day))
        }
        return steps
    }

    // MARK: - Undo

    /// Takes the wish on the page back, as the app's own Undo keeps it.
    func undo() {
        guard canUndo, let front else { return }
        if let step = undos[front] { store.undo(step) } else { _ = takeBack(front) }
    }

    /// Takes back all that was done for a wish, the last thing first. What the person has done since stands: a task they finished, moved on
    /// or reworded by hand stays as they left it, and so does what it remembers. The words go back to the line, to be put
    /// another way.
    private func takeBack(_ id: UUID) -> Bool {
        guard !working, let run = runs.first(where: { $0.id == id }) else { return false }
        undos[id] = nil
        let any = putBack(run.steps)
        // (With what was only said after it: that was about the plan.)
        if let at = runs.firstIndex(where: { $0.id == id }) { runs = Array(runs[..<at]) + runs[(at + 1)...].filter { !$0.steps.isEmpty } }
        save()
        if id == front { back() }
        if draft.isEmpty, let written = run.written { draft = written }
        return any
    }

    /// The same of some steps, the last first; false: nothing was left to put back.
    private func putBack(_ steps: [Step]) -> Bool {
        var any = false
        for step in steps.reversed() {
            switch step {
            case .added(let id, let title, let day, let step, let rested):
                guard let task = store.task(id), !task.done, task.title == title, task.date == day, task.notes.isEmpty, task.parts?.isEmpty != false else { continue }
                if let step {
                    store.removeStep(id)
                    goals.giveBack(step)
                    if rested { habits.rest(step.goalId, today: clock.today, false) }
                } else {
                    store.remove(id)
                }
            case .moved(let id, let from, let to):
                guard let task = store.task(id), !task.done, task.date == to else { continue }
                store.move(id, to: from)
            case .renamed(let id, let was, let now):
                guard store.task(id)?.title == now else { continue }
                store.edit(id, TaskPatch(title: was))
            case .sized(let id, let was, let by, let now):
                guard store.task(id)?.size == now else { continue }
                store.edit(id, TaskPatch(size: was.map { .to($0, by: by ?? .ai, restore: true) } ?? .cleared))
            case .removed(let task):
                guard store.task(task.id) == nil else { continue }
                store.restore(task)
            case .remembered(let was, let now):
                guard about?.notes == now else { continue }
                remember(was)
            }
            any = true
        }
        return any
    }

    // MARK: - What it keeps to

    var rules: [String] { AgentMemory.rules(about?.notes ?? "") }

    /// One more; false: there is no room for it.
    func keep(_ rule: String) -> Bool {
        guard let notes = AgentMemory.with(rule, about?.notes ?? "") else { return false }
        remember(notes)
        return true
    }

    func forget(_ rule: String) { remember(AgentMemory.without(rule, about?.notes ?? "")) }

    private func remember(_ notes: String) {
        guard let was = about?.notes, was != notes else { return }
        about?.notes = notes
        let before = saving
        saving = Task {
            await before?.value
            do {
                _ = try await backend.agentRemember(notes)
            } catch APIError.unauthorized {
                onUnauthorized()
            } catch {
                // (Unless it was changed again meanwhile: that goes out next.)
                if about?.notes == notes { animated(Motion.settle) { about?.notes = was } }
                toaster.show(store.isOnline ? tr("That couldn’t be saved. Try again in a moment.") : tr("You’re offline. Try again when you’re back."))
            }
        }
    }

    // MARK: - Kept on the device

    private struct Kept: Codable {
        let day: DayKey
        let runs: [Run]
        /// What waits to be decided on, and the wish it came of.
        var offers: [AgentOffer]?
        var front: UUID?
    }

    private static func key(_ account: String) -> String { "agentRuns.\(account)" }
    private static func metKey(_ account: String) -> String { "agentMet.\(account)" }
    private static func hushKey(_ account: String) -> String { "agentHushed.\(account)" }

    /// Today's wishes, as this device kept them, and what still waits to be decided on (a question it asked last time doesn't).
    private func bringBack() {
        (runs, offers) = ([], [])
        guard let data = defaults?.data(forKey: Self.key(account)), let kept = try? JSONDecoder().decode(Kept.self, from: data) else { return }
        let now = kept.day == clock.today, waits = (kept.offers ?? []).filter { now || $0.day >= clock.today }
        runs = kept.runs.filter { (now && !$0.steps.isEmpty) || (!waits.isEmpty && $0.id == kept.front) }
        guard !waits.isEmpty, let front = kept.front, runs.contains(where: { $0.id == front }) else { return }
        (offers, self.front) = (waits, front)
    }

    private func put(_ run: Run) {
        if let at = runs.firstIndex(where: { $0.id == run.id }) { runs[at] = run } else { runs = (runs + [run]).suffix(Self.keep) }
    }

    private func save() {
        guard let defaults else { return }
        if runs.isEmpty { return defaults.removeObject(forKey: Self.key(account)) }
        defaults.set(try? JSONEncoder().encode(Kept(day: day, runs: runs, offers: offers, front: offers.isEmpty ? nil : front)), forKey: Self.key(account))
    }

    /// Signed out, or the account's data is gone: nothing of it stays here.
    func forgetAll() {
        work?.cancel()
        clear()
        (runs, offers, draft, about, held, last, met) = ([], [], "", nil, nil, nil, false)
        noticing?.cancel()
        (findings, noticed, hushed) = ([], false, [:])
        defaults?.removeObject(forKey: Self.hushKey(account))
        defaults?.removeObject(forKey: Self.metKey(account))
        defaults?.removeObject(forKey: Self.key(account))
    }
}
