import SwiftUI

/// What has just been said, as the Day page shows it: these tasks lead the list of `day`, in the order they were said,
/// whatever day they are for (one for another day says which, and leaves for it once the talk is over). `waiting`: one
/// more is on its way.
struct Spoken: Equatable {
    let day: DayKey
    var ids: [String] = []
    var waiting = false
}

/// Speak, as the app holds it (src/components/voice/useSpeak.ts). The talk with the server (`Talk`) outlives its screen
/// (`SpeakScreen`): while the person speaks, every task goes into their list the moment it is known, and when they press
/// Done the screen leaves at once; what is still on its way lands in the list a moment later. One for each account, for
/// as long as it is signed in.
@MainActor
@Observable
final class SpeakModel {
    /// Where the screen is: not there, the whole window, over the day's list, or on its way out.
    enum Stage { case off, sky, list, leaving }

    /// How long things take.
    struct Pace {
        var talk = Talk.Pace()
        /// After a task has landed, how long until the list says that another is on its way: most phrases hold just one.
        var more: Duration = .milliseconds(450)
        /// Once everything has landed: how long the tasks of other days stay, how far apart they leave, and when it is
        /// tried again while the person has one of them in hand.
        var stay: Duration = .milliseconds(2400)
        var apart: Duration = .milliseconds(70)
        var held: Duration = .milliseconds(1200)
        /// The screen's way out.
        var leave: Duration = .milliseconds(440)
    }

    private(set) var stage = Stage.off
    /// The screen stands over the list, small, rather than being the whole window (on its way out it stays as it was).
    private(set) var over = false
    /// The page stands under the window's foot, drawn, about to come up into its place.
    private(set) var rising = false
    private(set) var spoken: Spoken?
    /// What keeps the last words from becoming tasks.
    private(set) var trouble: AIFailure?
    /// The open screen: a new one at each opening, gone once it has left.
    private(set) var screen: SpeakScreen?
    /// How many tasks of this talk have come into the list.
    private(set) var count = 0
    /// Tasks of other days on their way out of the list: to a later day (1) or an earlier one (-1).
    private(set) var leaving: [String: Int] = [:]
    /// What was typed and hasn't become tasks yet: it is there again when the box is.
    var typed = ""

    /// The task whose words are being changed by hand (the Day page says).
    @ObservationIgnored var editing: String?
    /// Whether the device has a network at all.
    @ObservationIgnored private(set) var online: Bool
    /// Nothing is being said or waited for any more: work put off meanwhile can go on.
    @ObservationIgnored var onQuiet: () -> Void = {}

    /// A task of this talk. `asked`: how it was when the server last read the list, so that what the person has changed by
    /// hand since then stays as they left it. `gone`: taken back out by the talk itself.
    private struct Entry {
        let id: String
        var asked: TaskDraft
        /// The day the talk put it on.
        var date: DayKey
        var gone = false

        init(id: String, _ draft: TaskDraft) {
            self.id = id
            asked = draft
            date = draft.date
        }
    }

    /// Where the person was when Speak opened.
    private struct Place {
        let tab: Router.Tab
        let selected: DayKey
        let month: DayKey
        var focus: Bool
    }

    /// Where it all stands, and the tasks coming into their rows.
    @ObservationIgnored let place = SpeakPlace()
    @ObservationIgnored let arrivals = Arrivals()

    @ObservationIgnored let backend: Backend
    @ObservationIgnored let prefs: Preferences
    /// UI tests and `-speak`: a voice made up instead of the microphone.
    @ObservationIgnored let simulated: Bool
    @ObservationIgnored private let store: TaskStore
    @ObservationIgnored private let router: Router
    @ObservationIgnored private let toaster: Toaster
    @ObservationIgnored private let clock: TodayClock
    @ObservationIgnored private let pace: Pace
    @ObservationIgnored private let send: Talk.Send

    @ObservationIgnored private var talk: Talk?
    @ObservationIgnored private var made: [Entry] = []
    /// Where the last task said for each day went: the next one goes right under it.
    @ObservationIgnored private var places: [DayKey: Double] = [:]
    @ObservationIgnored private var undo: TaskStore.UndoStep?
    /// The day of a task said without one, and the list it is spoken into.
    @ObservationIgnored private var day: DayKey
    /// The person's latest task titles as the talk began: what the speech model hears names and terms better by, and what
    /// the spoken language is guessed from.
    @ObservationIgnored private(set) var sample: [String] = []
    @ObservationIgnored private var from: Place?
    /// Each opening has its number: what an earlier one still sends doesn't end a later one.
    @ObservationIgnored private(set) var session = 0
    /// The listener is still to hand over what was said last.
    @ObservationIgnored private var coming = false
    @ObservationIgnored private var more: Task<Void, Never>?
    @ObservationIgnored private var departure: Task<Void, Never>?
    @ObservationIgnored private var closing: Task<Void, Never>?
    /// What the list says stands in the way, until it no longer does.
    @ObservationIgnored private var said: (why: AIFailure, toast: UUID)?

    /// `send`: the server's answer to a phrase (the tests write their own).
    init(backend: Backend, store: TaskStore, router: Router, toaster: Toaster, clock: TodayClock, prefs: Preferences,
         simulated: Bool = false, online: Bool = true, pace: Pace = Pace(), send: Talk.Send? = nil) {
        self.backend = backend
        self.store = store
        self.router = router
        self.toaster = toaster
        self.clock = clock
        self.prefs = prefs
        self.simulated = simulated
        self.online = online
        self.pace = pace
        self.send = send ?? { try await backend.speak($0, audio: $1) }
        day = clock.today
    }

    // MARK: The screen

    /// Speak opens (`typing`: with the box to type in). Pressed again before the last tasks have come, the same talk goes
    /// on; pressed while it listens, it is done.
    func open(typing: Bool = false) {
        if stage == .sky || stage == .list { screen?.done(); return }
        stay()
        closing?.cancel()
        // What is being written on the page is kept, and the keyboard steps aside.
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if let talk, !talk.closed { talk.goOn() } else { begin() }
        // (opened again as it was leaving: the way back is the same)
        if stage == .off { from = Place(tab: router.tab, selected: router.selected, month: router.month, focus: router.focus) }
        trouble = nil
        unsay()
        session += 1
        router.focus = false
        go(.sky) { screen = SpeakScreen(self, session: session, typing: typing) }
    }

    /// A talk starts, into the day on screen (today from a day gone by, or from a page that is no day).
    private func begin() {
        day = router.tab == .day && router.selected > clock.today ? router.selected : clock.today
        sample = store.tasks.values.sorted { $0.updatedAt > $1.updatedAt }.prefix(40).map(\.title)
        spoken = nil
        renew()
    }

    private func renew() {
        talk = Talk(host: self, pace: pace.talk, send: send)
        made = []
        places = [:]
        undo = nil
        count = 0
    }

    /// The number the next phrase will have.
    var next: Int { talk?.count ?? 0 }

    /// A phrase is over: off it goes, and the list comes into sight under the sky. (After the `last` one the screen leaves
    /// anyway: `done`, `finish`.)
    func hear(_ phrase: Listener.Phrase, last: Bool, in session: Int) {
        let ends = last && session == self.session
        switch phrase {
        case .recorded(let audio, let guess): talk?.hear(audio, guess: guess, last: ends)
        case .written(let words): talk?.say(words, last: ends)
        }
        if !last { comeUp() }
    }

    /// The person has finished: once everything said is in the list, the talk is over. (Unless Speak was opened again
    /// meanwhile: then the talk goes on there.)
    func finish(in session: Int) {
        guard session == self.session, let talk else { return }
        coming = false
        talk.finish()
        if !talk.closed { waiting(talk.pending) }
    }

    /// Done: the screen leaves at once, and the list is there. `coming`: something said just now is still to be sent (then
    /// `hear` follows, and `finish`).
    func done(coming: Bool) {
        guard stage == .sky || stage == .list else { return }
        self.coming = coming
        let more = coming || talk?.pending == true
        // (over the list already, the person may have gone on to another page: they stay there)
        if stage == .sky { bring(waiting: more) } else { waiting(more) }
        go(.leaving)
        if let stuck = talk?.stuck { say(stuck) }
    }

    /// Closed before anything was said: as if it had never been open. (What an earlier opening sent still comes.)
    func cancel() {
        guard stage == .sky || stage == .list, let talk else { return }
        if talk.count > 0 { finish(in: session) } else { talk.drop() }
        go(.leaving)
    }

    /// Sends again what couldn't get through.
    func again() {
        talk?.again()
    }

    /// The first phrase is over: the screen gets out of its way. The sky goes up, and the list comes up under it.
    private func comeUp() {
        guard stage == .sky, !rising else { return }
        bring(waiting: true)
        rising = true
        Task {
            // The day is drawn, under the window's foot, before it sets off.
            await NextFrame.drawn()
            if rising { go(.list) }
        }
    }

    /// The day being spoken into comes on, what was just said at its top.
    private func bring(waiting: Bool) {
        spoken = Spoken(day: day, ids: spoken?.ids ?? [], waiting: waiting)
        guard router.tab != .day || router.selected != day else { return }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { router.open(day) }
    }

    private func go(_ next: Stage, with change: () -> Void = {}) {
        withAnimation(TaskActions.motion(next == .sky ? Motion.out() : next == .list ? SpeakRoom.glide : SpeakRoom.back)) {
            change()
            stage = next
            if next != .leaving { over = next == .list }
            rising = false
        }
        router.showSpeak = next == .sky || next == .list
        guard next == .leaving else { return }
        screen?.hush()
        closing?.cancel()
        closing = Task { [weak self, pace] in
            try? await Task.sleep(for: pace.leave)
            if !Task.isCancelled { self?.closed() }
        }
    }

    /// The screen has gone.
    private func closed() {
        stage = .off
        over = false
        screen = nil
        back()
        quiet()
    }

    /// Whether something is being said, or what was said still leads the list.
    var busy: Bool { stage != .off || spoken != nil }

    private func quiet() {
        if !busy { onQuiet() }
    }

    // MARK: The way back

    /// Back to where Speak was opened, if the person is still where it took them: to focus, and (`page`: nothing came of
    /// it) to the page they were on.
    private func back(page: Bool = false) {
        guard let from, router.tab == .day, router.selected == day || router.selected == from.selected else { return }
        if page {
            router.selected = from.selected
            router.month = from.month
            router.tab = from.tab
        }
        guard from.focus, stage == .off else { return }
        self.from?.focus = false
        router.focus = true
    }

    /// The page on screen has changed. Away from the day spoken into, what was said stands where it belongs.
    func pageChanged() {
        guard let spoken, router.tab != .day || router.selected != spoken.day else { return }
        stay()
        from = nil
        self.spoken = nil
        quiet()
    }

    // MARK: Leaving the app, and the network

    /// The app goes to the background: listening ends as Done would. Whether something said is still on its way to the
    /// server.
    func movedToBackground() -> Bool {
        screen?.done()
        return unfinished
    }

    /// Whether something said is still to reach the server, and can.
    var unfinished: Bool {
        guard let talk, !talk.closed, talk.stuck == nil else { return false }
        return coming || talk.pending
    }

    /// Back on the network: what couldn't get through goes again by itself.
    func networkChanged(available: Bool) {
        online = available
        if available { again() }
    }

    /// Signed out: nothing more is heard or said.
    func stop() {
        stay()
        more?.cancel()
        closing?.cancel()
        talk?.drop()
        unsay()
        screen?.hush()
        screen = nil
        stage = .off
        over = false
        rising = false
        router.showSpeak = false
    }

    // MARK: The tasks of the talk

    /// The ones in the list now, in the order they were said.
    private var alive: [TaskItem] {
        made.compactMap { $0.gone ? nil : store.task($0.id) }
    }

    /// Whether a task is where the talk put it. (One the person has sent to another day is there already.)
    func put(_ task: TaskItem) -> Bool {
        made.contains { $0.id == task.id && $0.date == task.date }
    }

    /// The person moved a task by hand: put before another one said, it stands among them; elsewhere, in its own day.
    func moved(_ id: String, before next: String?) {
        guard let ids = spoken?.ids else { return }
        var rest = ids.filter { $0 != id }
        if let at = next.flatMap({ rest.firstIndex(of: $0) }) { rest.insert(id, at: at) } else if rest.count < ids.count { rest.append(id) }
        if rest != ids { spoken?.ids = rest }
    }

    /// The next place on a day: its top for the first task, right under the one before for the rest.
    private func position(on date: DayKey) -> Double {
        let position = places[date].map { $0 + 1 } ?? TaskSorting.placeBetween(nil, store.openInOrder(on: date).first)
        places[date] = position
        return position
    }

    /// It comes out of the stars. (Under the whole screen, opened again over the last tasks, it lands out of sight.)
    private func arrive(_ id: String, placed: Bool) {
        guard stage != .sky else { return }
        guard !UIAccessibility.isReduceMotionEnabled else { return arrivals.begin(id, .focuses(title: true, day: true)) }
        let room = place.room
        arrivals.begin(id, .falls(from: stage == .list && room.tall ? room.stars : nil, placed: placed))
        screen?.sky.flare()
    }

    /// One Undo takes back everything said in one go, however much of it there is by then, and what is still coming.
    private func takeBack() -> Bool {
        let left = alive
        let listening = stage == .sky || stage == .list
        if let talk, !talk.closed {
            talk.drop()
            trouble = nil
            unsay()
        }
        stay()
        more?.cancel()
        undo?.done = left.count == 1 ? "Task removed" : "\(left.count) tasks removed"
        list {
            for task in left { store.remove(task.id) }
            spoken = listening ? Spoken(day: day) : nil
        }
        if listening {
            // (what they say next begins a talk of its own)
            renew()
            screen?.startOver()
        } else {
            made = []
            quiet()
        }
        return !left.isEmpty
    }

    /// A change in the list, with the list's own motion.
    private func list(_ change: () -> Void) {
        withAnimation(TaskActions.motion(Motion.settle), change)
    }

    // MARK: Once it is over

    /// The talk is over, whichever way: what it had set up is put back.
    private func wrapUp() {
        waiting(false)
        trouble = nil
        if made.isEmpty {
            // Nothing came of it: back to the page the person was on.
            if spoken != nil { list { spoken = nil } }
            back(page: true)
        } else {
            release()
        }
        quiet()
    }

    /// Everything has landed: a moment later the tasks of other days leave the list for them, one after another, and what
    /// was said stands where it belongs.
    private func release() {
        stay()
        departure = Task { [weak self, pace] in
            try? await Task.sleep(for: pace.stay)
            // Ones the person has taken up wait for them.
            while !Task.isCancelled, self?.inHand == true { try? await Task.sleep(for: pace.held) }
            guard !Task.isCancelled else { return }
            for task in self?.guests ?? [] where !UIAccessibility.isReduceMotionEnabled {
                self?.depart(task)
                try? await Task.sleep(for: pace.apart)
                guard !Task.isCancelled else { return }
            }
            if self?.leaving.isEmpty == false { try? await Task.sleep(for: .seconds(Tokens.Motion.base)) }
            guard !Task.isCancelled else { return }
            self?.settle()
        }
    }

    private var guests: [TaskItem] {
        guard let spoken else { return [] }
        return alive.filter { $0.date != spoken.day && put($0) }
    }

    private var inHand: Bool {
        guests.contains { [editing, router.selectedTask, router.goalPick?.task].contains($0.id) }
    }

    /// The row slides toward its day as it fades (as `ListEditor.leave` does), then the list closes up.
    private func depart(_ task: TaskItem) {
        guard let spoken else { return }
        withAnimation(Motion.in(Tokens.Motion.base)) { leaving[task.id] = task.date > spoken.day ? 1 : -1 }
    }

    /// (Their rows stay out of sight as the list closes up over them.)
    private func settle() {
        list { spoken = nil }
        quiet()
    }

    /// The tasks of other days stay a while longer.
    private func stay() {
        departure?.cancel()
        if !leaving.isEmpty { leaving = [:] }
    }

    // MARK: What stands in the way

    /// Nothing does any more.
    private func unsay() {
        if let said { toaster.dismiss(said.toast) }
        said = nil
    }

    /// Said by the list itself (the screen has gone), with a way on where there is one.
    private func say(_ why: AIFailure) {
        guard said?.why != why else { return }
        guard why != .limit, why != .notConfigured else { toaster.show(VoiceCopy.sorting(why)); return }
        let toast = toaster.keep(VoiceCopy.sorting(why), action: "Try again") { [weak self] in
            self?.said = nil
            self?.again()
        }
        said = (why, toast)
    }
}

// MARK: - What the talk does in the list

extension SpeakModel: TalkHost {
    func about() -> SpeakAsk {
        SpeakAsk(today: clock.today, weekStart: prefs.weekStart, day: day, context: SpokenLanguage.context(sample))
    }

    func list() -> [Made] {
        made.indices.compactMap { i in
            guard !made[i].gone, let task = store.task(made[i].id) else { return nil }
            // (a title being written right now may be empty for a moment)
            made[i].asked = TaskDraft(title: task.title.isEmpty ? made[i].asked.title : task.title, notes: task.notes, date: task.date)
            return Made(id: task.id, draft: made[i].asked)
        }
    }

    func add(_ task: TaskDraft) {
        let position = position(on: task.date)
        // It takes the place kept for it: nothing moves. Where none was, the list makes room.
        let placed = spoken?.waiting == true
        let id = withAnimation(placed ? nil : TaskActions.motion(Motion.settle)) {
            let id = store.create(title: task.title, notes: task.notes, date: task.date, position: position).id
            spoken?.ids.append(id)
            spoken?.waiting = false
            arrive(id, placed: placed)
            return id
        }
        made.append(Entry(id: id, task))
        typed = ""
        count += 1
        if undo == nil { undo = store.remember("") { [weak self] in self?.takeBack() ?? false } }
        // If more is still coming, that shows a moment later.
        more?.cancel()
        more = Task { [weak self, pace] in
            try? await Task.sleep(for: pace.more)
            guard !Task.isCancelled, let self, self.talk?.pending == true else { return }
            self.waiting(true)
        }
    }

    func change(_ id: String, to task: TaskDraft) {
        // (changed by hand since the server read the list: that stays)
        guard let i = made.firstIndex(where: { $0.id == id && !$0.gone }), let now = store.task(id), editing != id,
              now.title == made[i].asked.title, now.notes == made[i].asked.notes, now.date == made[i].asked.date else { return }
        made[i].asked = task
        made[i].date = task.date
        list {
            store.edit(id, TaskPatch(title: task.title, notes: task.notes, date: task.date,
                                     position: task.date == now.date ? nil : position(on: task.date)))
            if stage != .sky { arrivals.begin(id, .focuses(title: task.title != now.title, day: task.date != now.date)) }
        }
    }

    func remove(_ id: String) {
        guard let i = made.firstIndex(where: { $0.id == id && !$0.gone }) else { return }
        made[i].gone = true
        count -= 1
        list {
            spoken?.ids.removeAll { $0 == id }
            store.remove(id)
        }
    }

    func left(_ tokens: Int) {
        AIOffer.shared.left(tokens)
    }

    /// Something said isn't in the list yet: a place is kept for it there.
    func waiting(_ yes: Bool) {
        more?.cancel()
        guard let spoken, spoken.waiting != yes else { return }
        list { self.spoken?.waiting = yes }
    }

    func fail(_ why: AIFailure?) {
        guard why != .limit, why != .notConfigured else {
            // Nothing more can be heard today: the screen leaves, and the list says why.
            talk?.drop()
            if stage == .sky || stage == .list { go(.leaving) }
            wrapUp()
            say(why!)
            Task { [backend] in await AIOffer.shared.refresh(backend) }
            return
        }
        trouble = why
        guard let why else { return unsay() }
        // (while the screen is there, it says this itself)
        if stage == .off || stage == .leaving { say(why) }
    }

    func end() {
        let all = alive
        if let undo, !all.isEmpty {
            let days = Set(all.map(\.date))
            let whereTo = days.count == 1 ? " for \(TaskStore.dayLabel(all[0].date, today: clock.today))" : ""
            toaster.show("Added \(Dates.plural(all.count, "task"))\(whereTo)", action: "Undo") { [store] in _ = store.undo(undo) }
            Haptics.success()
        } else if made.isEmpty {
            // (typed: the words are still there to say another way)
            let again = !typed.isEmpty
            toaster.show(VoiceCopy.nothing(refused: talk?.refused == true, silent: talk?.empty == true), action: again ? "Try again" : "Speak again") { [weak self] in
                self?.open(typing: again)
            }
        }
        wrapUp()
    }

    func signedOut() {
        stop()
        store.onUnauthorized?()
    }

    func heard(_ n: Int, _ text: String) {
        screen?.heard(n, text)
    }

    func sorted(_ n: Int, open: Bool) {
        screen?.sorted(n, open: open)
    }
}
