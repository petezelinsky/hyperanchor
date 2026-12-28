import SwiftUI

/// What has just been said, as the Day page shows it: these tasks lead the list of `day`, in the order they were said,
/// whatever day they are for (one for another day carries its date). They stay there for as long as the person looks at
/// that list; the next time it comes on, each task is on its own day.
struct Spoken: Equatable {
    let day: DayKey
    var ids: [String] = []
}

/// Speak, as the app holds it (src/components/voice/useSpeak.ts): one calm movement from the voice to the list.
///
/// While the person talks, the screen (`SpeakLayer`) has the whole window and stands still. Each task goes into their list
/// the moment it is said (`Talk`), behind that screen, where nobody has to watch things come and go; a line on the screen
/// counts them. When they press Done, everything is there already, as this device understood it, and the sky turns into the new
/// tasks (`Arrivals`): that is the only time anything moves. What the server puts right after that changes softly where it
/// stands, and what only it could hear comes into the list by itself. One for each account, for as long as it is signed in.
@MainActor
@Observable
final class SpeakModel {
    /// Where the screen is: not there; the whole window; the whole window, Done (what was said last is on its way into the
    /// list); turning into the new tasks in the list, which is there to use again; or fading out, with nothing to show there.
    enum Stage { case off, sky, settling, landing, leaving }

    /// Why nothing came of a talk: it couldn't be sorted, nothing was heard, or there is no task in it.
    enum Nothing { case refused, silent, noTasks }

    /// How long things take. From Done to the list, at least: the words go out first, and the sky takes that in (typed, it
    /// has to open first). At most: with some tasks there already the last ones can come later, softly; with none yet, a
    /// slow answer isn't worth holding the person up for.
    struct Pace {
        var talk = Talk.Pace()
        var least: Duration = .zero
        var leastTyped: Duration = .milliseconds(1300)
        /// (Nobody waits for the server once Done is pressed: only the last word is still on its way out of the microphone.)
        var most: Duration = .milliseconds(350)
        var mostEmpty: Duration = .seconds(7)
        /// Nothing is there by then: what this device can make of the words is, until the server has said better.
        var alone: Duration = .seconds(2)
        /// When what was said last isn't sorted by then, the screen says that it is on it, and for long enough to be read.
        /// (Only when it does take long, and nobody waits for the word's sake.)
        var sortingAfter: Duration = .milliseconds(620)
        var leastSorting: Duration = .milliseconds(90)
        /// At the foot of the window, that it is still being sorted stands for at least so long.
        var leastNote: Duration = .milliseconds(1200)
        /// The screen's way out: over the new tasks (its stars may take longer), with nothing to show there, and with Reduce
        /// Motion.
        var landing: Duration = .seconds(Dawn.lasts + 0.08)
        var leaving: Duration = .seconds(Dawn.lasts + 0.08)
        var reduced: Duration = .milliseconds(160)
        /// Away from the app for so long: when it is looked at again, the tasks of other days are on their own days.
        var away: Duration = .seconds(60)
    }

    private(set) var stage = Stage.off
    private(set) var spoken: Spoken?
    /// After Done: what was said last is still being sorted.
    private(set) var sorting = false
    /// Of the talk on the screen: what stands in its way, why nothing came of it, how many of its tasks are in the list.
    private(set) var trouble: AIFailure?
    private(set) var nothing: Nothing?
    private(set) var count = 0
    /// Something said isn't in the list yet, or may still be put right there.
    private(set) var pending = false
    /// The open screen: a new one at each opening, gone once it has left.
    private(set) var screen: SpeakScreen?
    /// Speak was opened over Focus, and leaves them there: there is no list to show anything in.
    private(set) var inFocus = false
    /// What was typed and hasn't become tasks yet: it is there again when the box is.
    var typed = ""

    /// The task whose words are being changed by hand (the Day page says).
    @ObservationIgnored var editing: String?
    /// Whether the device has a network at all.
    @ObservationIgnored private(set) var online: Bool
    /// Nothing is being said or waited for any more: work put off meanwhile can go on.
    @ObservationIgnored var onQuiet: () -> Void = {}
    /// The person's latest task titles: what the spoken language is guessed from, and names and terms are heard better by.
    @ObservationIgnored private(set) var sample: [String] = []
    /// The tasks coming into their rows.
    @ObservationIgnored let arrivals = Arrivals()
    /// The dark it opens in, and its sky.
    @ObservationIgnored let night = NightStage()

    @ObservationIgnored let backend: Backend
    @ObservationIgnored let prefs: Preferences
    /// UI tests and `-speak`: a voice made up instead of the microphone.
    @ObservationIgnored let simulated: Bool
    /// This device reads what is said by itself as well. (The tests of what the server does go without that.)
    @ObservationIgnored private let reads: Bool
    @ObservationIgnored private let store: TaskStore
    @ObservationIgnored private let router: Router
    @ObservationIgnored private let toaster: Toaster
    @ObservationIgnored private let clock: TodayClock
    @ObservationIgnored private let pace: Pace
    @ObservationIgnored private let send: Talk.Send

    /// The talks still going on, and those that can still be taken back; and the one whose tasks lead the list.
    @ObservationIgnored private var talks: [Said] = []
    @ObservationIgnored private var leading: Said?
    /// The talk on the screen.
    @ObservationIgnored private var current: Said?
    /// What led the list before Done, and the page the person was on, for when nothing comes of it.
    @ObservationIgnored private var before: (it: Said?, spoken: Spoken?)
    @ObservationIgnored private var from: (tab: Router.Tab, selected: DayKey, month: DayKey)?
    /// When Done was pressed, and what goes on from there by itself.
    @ObservationIgnored private var since = ContinuousClock.now
    @ObservationIgnored private var next: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    /// What Cancel has taken out of the list again.
    @ObservationIgnored private var canceled: (it: Said, tasks: [TaskItem])?
    /// What the foot of the window says about a talk whose screen has gone, for as long as it is so.
    @ObservationIgnored private var said: (it: Said, why: AIFailure?, at: ContinuousClock.Instant, toast: UUID)?
    /// When the app went out of sight.
    @ObservationIgnored private var left: ContinuousClock.Instant?

    /// How brightly the sky answers a task that has got into the list.
    private static let answer = 0.5
    /// The list making room for a late task: unhurried, no bounce, and picked up where it is by the next one.
    private static let room = Animation.smooth(duration: Tokens.Motion.turn)

    /// `send`: the server's answer to a phrase (the tests write their own).
    init(backend: Backend, store: TaskStore, router: Router, toaster: Toaster, clock: TodayClock, prefs: Preferences,
         simulated: Bool = false, online: Bool = true, reads: Bool = true, pace: Pace = Pace(), send: Talk.Send? = nil) {
        self.backend = backend
        self.store = store
        self.router = router
        self.toaster = toaster
        self.clock = clock
        self.prefs = prefs
        self.simulated = simulated
        self.reads = reads
        self.online = online
        self.pace = pace
        self.send = send ?? { try await backend.speak($0, audio: $1) }
    }

    /// The screen has the whole window: what changes in the list then is out of sight.
    var covers: Bool { stage == .sky || stage == .settling }
    /// Something is being said, or was and isn't in the list yet as it will stay.
    var busy: Bool { stage != .off || pending }
    var today: DayKey { clock.today }

    // MARK: The talk

    /// Speak opens (`typing`: with the box to type in); pressed again while it listens, it is done. What an earlier talk
    /// still has to do goes on by itself.
    func open(typing: Bool = false) {
        switch stage {
        case .sky: screen?.done(); return
        case .settling: return
        case .landing, .leaving: closed()
        case .off: break
        }
        // (First of all: it is off at the very touch, whatever else there is to do.)
        inFocus = router.focus
        night.open(from: router.speakSign, size: router.speakSize, focus: inFocus)
        // What is being written on the page is kept, and the keyboard steps aside.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        // (what was said at the foot of the window a moment ago doesn't come back after Speak)
        if toaster.current?.id != said?.toast { toaster.dismiss() }
        sample = Self.latest(40, of: store.tasks.values)
        count = 0
        screen = SpeakScreen(self, typing: typing)
        go(.sky)
    }

    /// The titles changed last, the latest first (without putting all there are in order for it).
    private static func latest(_ n: Int, of tasks: some Collection<TaskItem>) -> [String] {
        var top: [(at: String, title: String)] = []
        for task in tasks where top.count < n || task.updatedAt > top[n - 1].at {
            let at = top.firstIndex { $0.at < task.updatedAt } ?? top.count
            top.insert((task.updatedAt, task.title), at: at)
            if top.count > n { top.removeLast() }
        }
        return top.map(\.title)
    }

    /// The talk that what is said now belongs to: the one on the screen, or a new one once that is over. `typed`: what has
    /// been typed for it.
    func start(typed: String = "") -> Said {
        if let current, !current.over {
            if !typed.isEmpty { current.typed = typed }
            return current
        }
        // (typed before, and it couldn't get through: the box has it still, so it goes with these words)
        if let current, !current.typed.isEmpty { current.talk.drop() }
        // Into the day on screen; today from a day gone by, or from a page that is no day.
        let day = router.tab == .day && router.selected > clock.today ? router.selected : clock.today
        let it = Said(self, store: store, talk: Talk(pace: pace.talk, send: send), day: day, context: SpokenLanguage.context(sample, end: reads), last: inFocus, reads: reads)
        it.typed = typed
        talks = talks.filter { !$0.talk.closed || $0.untold || $0.undo != nil } + [it]
        current = it
        count = 0
        nothing = nil
        trouble = nil
        changed()
        return it
    }

    /// Done: the screen goes over into the list as soon as what was said last is there.
    func done() {
        guard stage == .sky, let current else { return }
        current.done = true
        settle(current)
    }

    /// Nothing more is coming from this talk's microphone, or its box.
    func finish(_ it: Said) {
        it.over = true
        it.talk.finish()
        // (what couldn't get through while they talked gets another chance now)
        it.talk.again()
        if it === current { check() } else if !it.talk.closed { tell(it) }
    }

    /// Sends again what couldn't get through.
    func again() {
        if let current, current.over, current.talk.stuck != nil, stage == .sky { settle(current) }
        for it in talks { it.talk.again() }
    }

    /// Enough waiting: what there is so far is shown.
    func hurry() {
        guard stage == .settling else { return }
        if current?.alive.isEmpty == false { land() } else { leave(.leaving) }
    }

    /// Closed instead of Done: nothing is added. What was in the list already is taken out again, still out of sight.
    func cancel() {
        guard stage == .sky else { return }
        if let it = current {
            let tasks = it.alive
            it.talk.drop()
            changed()
            list { it.takeOut(tasks.map(\.id)) }
            canceled = (it, tasks)
            current = nil
        }
        leave(.leaving)
    }

    // MARK: From Done to the list

    private func go(_ stage: Stage) {
        self.stage = stage
        sorting = false
        screen?.hold(stage != .sky)
        if router.showSpeak != covers { router.showSpeak = covers }
    }

    /// Done: the list gets ready behind the screen, just as it will be when it comes into sight.
    private func settle(_ it: Said) {
        before = (leading, spoken)
        if !inFocus { show(it) }
        since = .now
        go(.settling)
        check()
        Task { [weak self, pace] in
            try? await Task.sleep(for: pace.sortingAfter)
            if let self, stage == .settling, current === it, !it.ready { sorting = true }
        }
        Task { [weak self, pace] in
            try? await Task.sleep(for: pace.alone)
            if let self, stage == .settling, current === it, it.alive.isEmpty { it.talk.hurry() }
        }
    }

    /// The day spoken into comes on, what was just said at its top.
    private func show(_ it: Said) {
        from = (router.tab, router.selected, router.month)
        router.selectedTask = nil
        let ids = it.alive.map(\.id)
        still {
            for id in ids { arrivals.wait(for: id) }
            lead(it, Spoken(day: it.day, ids: ids))
            if router.tab != .day || router.selected != it.day { router.open(it.day) }
        }
    }

    /// Goes on once what was said last is in the list, or has been waited for long enough.
    private func check() {
        guard stage == .settling, let it = current else { return }
        next?.cancel()
        let some = !it.alive.isEmpty
        let wait = it.ready ? (!it.typed.isEmpty ? pace.leastTyped : sorting ? pace.leastSorting : pace.least) : some ? pace.most : pace.mostEmpty
        let left = since + wait - .now
        if left > .zero {
            next = Task { [weak self] in
                try? await Task.sleep(for: left)
                if !Task.isCancelled { self?.check() }
            }
        } else if some {
            land()
        } else if it.ready {
            stay(it)
        } else {
            leave(.leaving)
        }
    }

    /// The new tasks are shown: the sky's stars set off for the letters of their titles. (In focus there is no list to show
    /// them in: the screen just leaves.)
    private func land() {
        guard !inFocus else { return leave(.leaving) }
        next?.cancel()
        next = Task { [weak self] in
            // (the last of them may have come just now: the list is drawn with it first)
            await NextFrame.drawn()
            guard let self, let spoken else { return }
            let titles = await arrivals.letters(of: spoken.ids)
            guard !Task.isCancelled, stage == .settling, screen != nil else { return }
            leave(.landing, stars: arrivals.land(on: titles, from: night.stars, dawn: night.dawn, dark: night.isLit))
        }
    }

    /// Nothing came of it (yet): the screen stays and says why, and the page behind it is as it was.
    private func stay(_ it: Said) {
        if let from {
            still {
                router.selected = from.selected
                router.month = from.month
                router.tab = from.tab
                lead(before.it, before.spoken)
            }
        }
        from = nil
        arrivals.landed()
        if it.talk.closed {
            current = nil
            if it.why == nil { nothing = reason(it) }
        }
        screen?.stayed()
        go(.sky)
    }

    /// The screen's way out. `stars`: how long the sky's stars are on their way to the list (seconds).
    private func leave(_ stage: Stage, stars: Double = 0) {
        go(stage)
        screen?.hush()
        night.lift(flight: arrivals.flight)
        let time = UIAccessibility.isReduceMotionEnabled ? pace.reduced : max(.seconds(stars), stage == .landing ? pace.landing : pace.leaving)
        closing = Task { [weak self] in
            try? await Task.sleep(for: time)
            // (their clock starts with the first frame that is drawn, whatever else there was to do before it)
            while let late = self?.arrivals.landsIn, !Task.isCancelled { try? await Task.sleep(for: .seconds(late)) }
            // (and the dark isn't cut off while it is still getting light)
            let latest = ContinuousClock.now + .seconds(1)
            while self?.night.lifts == true, .now < latest, !Task.isCancelled { try? await Task.sleep(for: .seconds(1 / 60)) }
            if !Task.isCancelled { self?.closed() }
        }
    }

    /// The screen has gone. What is left to say is said at the foot of the window.
    private func closed() {
        closing?.cancel()
        let it = current, taken = canceled
        current = nil
        canceled = nil
        from = nil
        before = (nil, nil)
        trouble = nil
        nothing = nil
        screen = nil
        arrivals.landed()
        go(.off)
        if let it, it.made, holds(it) { typed = "" }
        // (put right while the stars were on their way to it: now it can be seen to change)
        if let it, !it.later.isEmpty {
            let later = it.later
            it.later = []
            for (id, task) in later { if let task { change(id, to: task, of: it) } else { remove(id, of: it) } }
        }
        // (one message at a time: this talk's own comes last, and stays)
        for other in talks where other.untold && other !== it { tell(other) }
        if let it { tell(it) }
        if let taken, !taken.tasks.isEmpty {
            toaster.show(tr("Canceled. Nothing was added."), action: trn(taken.tasks.count, "Add {n} task", "Add {n} tasks")) { [weak self] in
                self?.bringBack(taken.tasks, of: taken.it)
            }
        }
        if !busy { onQuiet() }
    }

    // MARK: What is said about a talk whose screen has gone

    /// The foot of the window says what stands in its way, or (nil) that more is to come.
    private func say(_ why: AIFailure?, of it: Said) {
        it.untold = covers
        guard !covers, said?.it !== it || said?.why != why else { return }
        let toast = if let why {
            toaster.keep(VoiceCopy.sorting(why), action: tr("Try again")) { [weak it] in it?.talk.again() }
        } else {
            toaster.keep(it.alive.isEmpty ? tr("Sorting what you said…") : tr("Sorting the rest…"))
        }
        said = (it, why, .now, toast)
    }

    private func unsay(_ it: Said) {
        guard let said, said.it === it else { return }
        toaster.dismiss(said.toast)
        self.said = nil
    }

    /// All of a talk is in the list: what came of it is said, with one Undo for all of it. When the server puts it right a moment later,
    /// the message says so too, if it is still there and says something else now.
    private func announce(_ it: Said) {
        if let note = said, note.it === it, note.why == nil {
            // (words that come and go in a blink only startle)
            let left = note.at + pace.leastNote - .now
            if left > .zero {
                Task { [weak self] in
                    try? await Task.sleep(for: left)
                    if let self, said?.toast == note.toast { announce(it) }
                }
                return
            }
        }
        unsay(it)
        it.untold = covers
        guard !covers else { return }
        let all = it.alive
        let stopped = it.why.map(VoiceCopy.sorting)
        if !all.isEmpty {
            let days = Set(all.map(\.date))
            let added = days.count == 1
                ? trn(all.count, "Added {n} task for {day}", "Added {n} tasks for {day}", ["day": TaskStore.dayLabel(all[0].date, today: today)])
                : trn(all.count, "Added {n} task", "Added {n} tasks")
            let more = stopped ?? (it.talk.refused ? VoiceCopy.partly : nil)
            let message = more.map { "\(added). \($0)" } ?? added, told = it.told
            guard told == nil || (told?.message != message && toaster.current?.id == told?.toast) else { return }
            var back: (@MainActor () -> Void)?
            if let step = it.undo { back = { [store] in store.undo(step) } }
            toaster.show(message, action: back == nil ? nil : tr("Undo"), perform: back)
            it.told = (toaster.current?.id, message)
            if told == nil { Haptics.success() }
        } else if let told = it.told {
            // (it was no task after all)
            it.told = nil
            if toaster.current?.id == told.toast { toaster.show(VoiceCopy.nothing(reason(it))) }
        } else if let stopped {
            toaster.show(stopped)
        } else if !it.made {
            // Typed: the words are still there to say another way.
            let typing = holds(it)
            toaster.show(VoiceCopy.nothing(reason(it)), action: typing ? tr("Try again") : tr("Speak again")) { [weak self] in self?.open(typing: typing) }
        }
    }

    /// Where a talk stands, now that no screen is there to show it.
    private func tell(_ it: Said) {
        if it.talk.closed || (it.ready && it.talk.stuck == nil) {
            announce(it)
        } else if let stuck = it.talk.stuck {
            say(stuck, of: it)
        } else if it.over {
            say(nil, of: it)
        }
    }

    private func reason(_ it: Said) -> Nothing {
        it.talk.refused ? .refused : it.talk.empty ? .silent : .noTasks
    }

    /// The box still holds what this talk was typed from.
    private func holds(_ it: Said) -> Bool {
        !it.typed.isEmpty && typed.trimmingCharacters(in: .whitespacesAndNewlines) == it.typed
    }

    // MARK: The list

    /// A change in the list. Behind the screen it is simply there; in sight the rows make room for it, softly.
    private func list(_ change: () -> Void) {
        if covers { still(change) } else { animated(TaskActions.motion(Self.room), change) }
    }

    private func still(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        AsEvent.run { withTransaction(transaction, change) }
    }

    private func lead(_ it: Said?, _ spoken: Spoken?) {
        leading = it
        if self.spoken != spoken { self.spoken = spoken }
    }

    /// The person went on to another page, or another day: what was said stands where it belongs.
    func pageChanged() {
        guard let spoken, !shows(spoken.day) else { return }
        lead(nil, nil)
        arrivals.landed()
    }

    private func shows(_ day: DayKey) -> Bool { router.tab == .day && router.selected == day }

    /// Whether a task that leads another day's list is where its talk put it. (One the person has sent to another day is
    /// there already.)
    func put(_ task: TaskItem) -> Bool {
        leading?.put(task) == true
    }

    /// The person moved a task by hand: put before another one said, it stands among them; elsewhere, in its own day.
    func moved(_ id: String, before next: String?) {
        guard let ids = spoken?.ids else { return }
        var rest = ids.filter { $0 != id }
        if let at = next.flatMap({ rest.firstIndex(of: $0) }) { rest.insert(id, at: at) } else if rest.count < ids.count { rest.append(id) }
        if rest != ids { spoken?.ids = rest }
    }

    /// One Undo takes back everything said in one go, however much of it there is by then, and what is still coming.
    private func undoable(_ it: Said) {
        guard it.undo == nil else { return }
        // (the store keeps this: it holds on to nothing that holds the store)
        it.undo = store.remember("") { [weak self, weak it] in
            guard let self, let it else { return false }
            return takeBack(it)
        }
    }

    private func takeBack(_ it: Said) -> Bool {
        let tasks = it.alive
        it.talk.drop()
        it.told = nil
        changed()
        unsay(it)
        it.undo?.done = trn(tasks.count, "Task removed", "{n} tasks removed")
        animated(TaskActions.motion(Motion.settle)) {
            it.takeOut(tasks.map(\.id))
            if leading === it { lead(nil, nil) }
        }
        return !tasks.isEmpty
    }

    /// Not canceled after all: the tasks are there again.
    private func bringBack(_ tasks: [TaskItem], of it: Said) {
        list {
            it.putBack(tasks)
            if shows(it.day) { lead(it, Spoken(day: it.day, ids: tasks.map(\.id))) }
            for task in tasks { arrivals.come(task.id) }
        }
        undoable(it)
        announce(it)
        if !busy { onQuiet() }
    }

    // MARK: Leaving the app, and the network

    /// The app goes to the background: listening ends as Done would. Whether something said is still on its way to the
    /// server.
    func movedToBackground() -> Bool {
        left = .now
        screen?.done()
        return unfinished
    }

    /// Whether something said is still to reach the server, and can.
    var unfinished: Bool { talks.contains(where: \.unfinished) }

    /// Back in sight: after a while away, what was said stands where it belongs.
    func becameActive() {
        defer { left = nil }
        if let left, .now - left > pace.away, stage == .off { still { lead(nil, nil) } }
    }

    /// Back on the network: what couldn't get through goes again by itself.
    func networkChanged(available: Bool) {
        online = available
        if available { again() }
    }

    /// Signed out: nothing more is heard or said.
    func stop() {
        for it in talks { it.talk.drop() }
        if let said { toaster.dismiss(said.toast) }
        next?.cancel()
        closing?.cancel()
        screen?.hush()
        talks = []
        said = nil
        current = nil
        canceled = nil
        from = nil
        before = (nil, nil)
        typed = ""
        trouble = nil
        nothing = nil
        pending = false
        screen = nil
        arrivals.landed()
        night.lift(flight: nil)
        lead(nil, nil)
        go(.off)
    }

    // MARK: What a talk does (`Said`)

    /// A new task, before `next` among the ones said, or after them. Answers its id.
    @discardableResult
    func add(_ task: TaskDraft, before next: String? = nil, to it: Said) -> String {
        var id = ""
        list {
            id = it.create(task, before: next)
            if leading === it, let ids = spoken?.ids { spoken?.ids.insert(id, at: next.flatMap(ids.firstIndex) ?? ids.count) }
            if !covers { arrivals.come(id) } else if leading === it { arrivals.wait(for: id) }
        }
        undoable(it)
        // (what stands on the screen stays as it is until that has gone)
        if holds(it), !covers { typed = "" }
        if it === current {
            count = it.alive.count
            if covers { night.flare(Self.answer) }
        }
        check()
        return id
    }

    func change(_ id: String, to task: TaskDraft, of it: Said) {
        // (its letters are on their way to it: in a moment)
        guard stage != .landing || it !== current else { return it.later.append((id, task)) }
        guard editing != id, let now = it.untouched(id) else { return }
        list {
            it.correct(id, to: task)
            if !covers { arrivals.freshen(id, title: task.title != now.title, day: task.date != now.date) }
        }
    }

    func remove(_ id: String, of it: Said) {
        guard stage != .landing || it !== current else { return it.later.append((id, nil)) }
        list {
            if leading === it { spoken?.ids.removeAll { $0 == id } }
            it.takeOut([id])
        }
        if it === current { count = it.alive.count }
    }

    /// Something said isn't in the list yet, or may still be put right; or all of it is there.
    func changed() {
        let now = talks.contains { $0.talk.working }
        guard pending != now else { return }
        pending = now
        if !busy { onQuiet() }
    }

    /// A talk can't go on for now (what was said is kept), or goes on again (nil).
    func fail(_ why: AIFailure?, of it: Said) {
        let here = it === current
        if why == .limit || why == .notConfigured {
            // Nothing more can be heard today.
            it.talk.drop()
            it.why = why
            changed()
            if here { screen?.hush() }
            Task { [backend] in await AIOffer.shared.refresh(backend) }
        }
        if here { trouble = why }
        guard let why else {
            // When that takes a while, the foot of the window says so.
            if let said, said.it === it, said.why != nil {
                Task { [weak self, pace] in
                    try? await Task.sleep(for: pace.sortingAfter)
                    if let self, self.said == nil, !it.talk.closed { tell(it) }
                }
            }
            return unsay(it)
        }
        if !here {
            if it.why == nil { say(why, of: it) } else { announce(it) }
        } else if stage == .sky, it.why != nil {
            // What there is goes into the list; with nothing there yet, the screen says it.
            if it.alive.isEmpty { current = nil } else { settle(it) }
        } else {
            check()
        }
    }

    /// Everything said is in the list, and nothing more will come.
    func ended(_ it: Said) {
        changed()
        if it === current { check() } else { announce(it) }
    }

    func heard(_ n: Int, _ text: String, of it: Said) {
        if it === current { screen?.heard(n, text) }
    }

    func signedOut() {
        stop()
        store.onUnauthorized?()
    }
}
