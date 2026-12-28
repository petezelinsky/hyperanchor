import Foundation
import Observation
import UIKit
import WidgetKit

/// Build settings from Info.plist (see Config/App.xcconfig).
enum AppConfig {
    static var apiBaseURL: URL {
        let raw = Bundle.main.object(forInfoDictionaryKey: "HAAPIBaseURL") as? String ?? ""
        return URL(string: raw).flatMap { $0.scheme == nil ? nil : $0 } ?? URL(string: "https://hyperanchor.app")!
    }

    /// Empty until a Google OAuth client of type iOS is configured.
    static var googleClientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "HAGoogleClientID") as? String ?? "").trimmingCharacters(in: .whitespaces)
    }

    static let privacyURL = URL(string: "https://hyperanchor.app/privacy")!
    static let termsURL = URL(string: "https://hyperanchor.app/terms")!
    static let supportURL = URL(string: "https://hyperanchor.app/support")!
}

/// Launch arguments for working without a server: `-demo` (sample data, signed in), `-uitest` (the same,
/// with fresh preferences), plus `-signedOut`, `-offline`, `-today YYYY-MM-DD`, `-appearance light|dark`,
/// `-tab day|week|month|goals|roadmap|analytics|agent`, `-speak` (with `-demo`: Speak open at launch), `-quickFocus`
/// (with `-demo`: the focus timer's minutes last a second), `-aiLeft N` (with `-demo`: today's AI tokens left, for the
/// Agent's "out of tokens"), `-aiSilent` (with `-demo`: Claude doesn't answer the Agent, which then does what it can by itself), `-calendar` (with `-demo`: made-up events over the day's tasks; `-calendar device`: the device's own), `-connected claude,cursor` (with `-demo`: the apps connected through the connector),
/// `-aiConsent ask|yes|no|early` (with `-demo`: the answer to the AI question for this launch; yes unless named, since the
/// demo's server is in memory and sends nothing anywhere; early: a yes from before the question spoke of the obstacles on
/// the Roadmap), `-newcomer` (with `-demo`: an account with nothing in it yet,
/// never welcomed: the first visit) and `-settings [account|usage|claude|shortcuts|notifications]` (with `-demo`: Settings open at
/// launch, on that page) for tests and screenshots.
struct LaunchOptions {
    let demo: Bool
    let uiTest: Bool
    let signedOut: Bool
    let offline: Bool
    let today: DayKey?
    let appearance: Preferences.Appearance?
    let tab: Router.Tab?
    let quickFocus: Bool
    /// With `-demo`: Speak opens at launch (screenshots of it).
    let speak: Bool
    /// With `-demo`: today's AI tokens left at launch.
    let aiLeft: Int?
    /// With `-demo`: Claude doesn't answer the Agent.
    let aiSilent: Bool
    let calendar: Bool
    let ownCalendar: Bool
    /// With `-demo`: the apps connected through the connector.
    let connected: [String]
    /// The demo's answer to the AI question (`.some(nil)`: asked); nil off the demo, where the person's own answer counts.
    let aiConsent: AIConsent.Answer??
    /// That answer is from before the question spoke of the obstacles on the Roadmap.
    let earlyConsent: Bool
    /// With `-demo`: an account with nothing in it yet, on its first visit.
    let newcomer: Bool
    /// With `-demo`: Settings open at launch, on this page.
    let settings: Router.SettingsPage?
    /// Debug builds, against a local server: a token of its own, signed in with at once.
    let token: String?

    init(_ arguments: [String]) {
        func value(_ name: String) -> String? {
            guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        uiTest = arguments.contains("-uitest")
        #if DEBUG && targetEnvironment(simulator)
        // (Opened from the simulator's own Home Screen: there is nobody to sign in there, so it shows the sample tasks.)
        demo = uiTest || arguments.contains("-demo") || arguments.count < 2
        #else
        demo = uiTest || arguments.contains("-demo")
        #endif
        #if DEBUG
        token = demo ? nil : value("-token")
        #else
        token = nil
        #endif
        signedOut = arguments.contains("-signedOut")
        offline = arguments.contains("-offline")
        today = value("-today").flatMap(DayKey.init)
        appearance = value("-appearance").flatMap(Preferences.Appearance.init)
        tab = value("-tab").flatMap(Router.Tab.init)
        quickFocus = demo && arguments.contains("-quickFocus")
        speak = demo && arguments.contains("-speak")
        aiLeft = demo ? value("-aiLeft").flatMap { Int($0) } : nil
        aiSilent = demo && arguments.contains("-aiSilent")
        calendar = demo && arguments.contains("-calendar")
        ownCalendar = calendar && value("-calendar") == "device"
        connected = demo ? value("-connected")?.split(separator: ",").map(String.init) ?? [] : []
        newcomer = demo && arguments.contains("-newcomer")
        if demo, arguments.contains("-settings") {
            settings = switch value("-settings") {
            case "account": .account
            case "usage": .usage
            case "claude": .claude
            case "shortcuts": .shortcuts
            case "notifications": .notifications
            case "calendar": .calendar
            default: .settings
            }
        } else {
            settings = nil
        }
        switch demo ? value("-aiConsent") ?? "yes" : nil {
        case "ask": aiConsent = .some(nil)
        case "no": aiConsent = .some(.no)
        case .some: aiConsent = .some(.yes)
        case nil: aiConsent = nil
        }
        earlyConsent = demo && value("-aiConsent") == "early"
    }
}

/// Owns the app's state objects and swaps the task store when the account changes.
@MainActor
@Observable
final class AppModel {
    let launch: LaunchOptions
    let session: Session
    let clock: TodayClock
    let prefs: Preferences
    let toaster = Toaster()
    let router: Router
    /// What the phone says by itself while the app sleeps.
    let reminders: ReminderDesk
    /// What is on the person's calendars, over the day's tasks.
    let calendar: CalendarDesk
    /// The signed-in account's tasks; nil while signed out.
    private(set) var store: TaskStore?
    /// The signed-in account's goals; nil while signed out.
    private(set) var goals: GoalStore?
    /// What its days are offered from the person's own history; nil while signed out.
    private(set) var habits: HabitStore?
    /// The signed-in account's agent: it plans on, whatever page is open; nil while signed out.
    private(set) var agent: Planner?
    /// What Claude sees coming on the way to the account's goals (the Roadmap marks it); nil while signed out.
    private(set) var obstacles: ObstacleStore?
    /// The steps Claude suggests where a goal has nothing planned (the Roadmap offers them); nil while signed out.
    private(set) var plans: PlanStore?
    /// Speak: what is said goes into the account's list; nil while signed out.
    private(set) var speak: SpeakModel?

    @ObservationIgnored private var account: String?
    /// Where this device's settings and answers are kept (fresh ones for UI tests).
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var network: NetworkMonitor?
    /// Claude's size guesses for the account's tasks that have none, in the background.
    @ObservationIgnored private var sizing: SizeGuessing?

    init(launch: LaunchOptions = LaunchOptions(ProcessInfo.processInfo.arguments)) {
        self.launch = launch
        clock = TodayClock(fixed: launch.today)
        if launch.quickFocus { FocusClock.minute = 1 }
        reminders = ReminderDesk(on: !launch.uiTest)
        calendar = CalendarDesk(samples: launch.demo && !launch.ownCalendar)
        LiveFocus.shared.on = !launch.uiTest
        let backend: Backend = launch.demo
            ? DemoBackend(today: clock.today, seed: !launch.newcomer, rich: !launch.uiTest, latency: launch.uiTest ? .milliseconds(30) : .milliseconds(150), offline: launch.offline)
            : HTTPBackend(baseURL: AppConfig.apiBaseURL)
        let keychain = launch.demo ? nil : Keychain()
        if let token = launch.token { keychain?.save(.init(token: token, user: AppUser(name: "Local", email: "local@example.test"))) }
        session = Session(backend: backend, keychain: keychain, signedIn: launch.demo && !launch.signedOut ? DemoBackend.user : nil)
        if let left = launch.aiLeft, let demo = backend as? DemoBackend {
            Task { await demo.setTokensLeft(left) }
        }
        if launch.aiSilent, let demo = backend as? DemoBackend {
            Task { await demo.setSilent() }
        }
        if !launch.connected.isEmpty, let demo = backend as? DemoBackend {
            Task { [apps = launch.connected] in await demo.setConnected(apps) }
        }

        if launch.uiTest {
            defaults = UserDefaults(suiteName: "app.hyperanchor.uitest")!
            defaults.removePersistentDomain(forName: "app.hyperanchor.uitest")
        } else {
            defaults = .standard
        }
        prefs = Preferences(defaults: defaults)
        if let a = launch.appearance { prefs.appearance = a }
        if launch.newcomer { prefs.welcomed = false }
        if launch.calendar {
            prefs.calendar = true
            Task { [calendar] in await calendar.ask() }
        }
        FirstSteps.shared.use(defaults, fresh: launch.newcomer)
        router = Router(today: clock.today, tab: launch.tab ?? .day)

        reminders.plan = { [weak self] in self?.notes() ?? [] }
        reminders.holds = { [weak self] kind, day, tasks in self?.stillSo(kind, day, tasks) ?? false }
        ReminderEar.shared.answered = { [weak self] in await self?.answered($0) }
        FocusHand.shared.act = { [weak self] act, task in await self?.focus(act, task) }
        accountChanged()
        if let page = launch.settings { router.openSettings(page) }
        network = NetworkMonitor { [weak self] available in
            guard self?.launch.demo == false else { return }
            self?.store?.networkChanged(available: available)
            self?.goals?.networkChanged(available: available)
            self?.speak?.networkChanged(available: available)
        }
    }

    /// Call after signing in or out.
    func accountChanged() {
        guard session.accountID != account else { return }
        account = session.accountID
        if session.accountID == nil {
            clearWidget()
            reminders.forgetAll()
            LiveFocus.shared.show(nil)
        }
        // This account's answer to the AI question on this device (nothing goes to the AI until it is yes).
        AIConsent.shared.use(account: session.accountID, defaults: defaults, fixed: launch.aiConsent, early: launch.earlyConsent)
        store = session.accountID.map { id in
            let cache = launch.demo ? nil : TaskCache(directory: TaskCache.defaultDirectory, account: id)
            let store = TaskStore(backend: session.backend, cache: cache)
            store.onError = { [toaster] message, retry in
                if let retry { toaster.show(message, action: tr("Try again"), perform: retry) } else { toaster.show(message) }
            }
            // Keep the cache: unsent changes go out if the same account signs back in.
            store.onUnauthorized = { [weak self] in self?.sessionEnded() }
            store.onAnyChange = { [reminders] in reminders.soon() }
            store.onCreated = { [weak self] task in
                guard let self, let time = TaskTime.of(task), task.date.date().addingTimeInterval(TimeInterval((time - prefs.timedAhead) * 60)) > .now else { return }
                offer(.timed(at: time - prefs.timedAhead))
            }
            store.onRunDone = { [weak self] run in self?.reached(run) }
            store.onRunGiven = { [weak self] run, gone in self?.given(run, gone) }
            return store
        }
        SizeHold.reset()
        sizing = store.map { store in
            // Where the server can (it has the key speaking uses, as the web asks) and the person allowed the AI, unless
            // turned off in Settings. While something is being said it waits: the words may still change.
            let sizing = SizeGuessing(backend: session.backend, store: store, today: { [clock] in clock.today },
                                      allowed: { [prefs, weak self] in
                                          prefs.sizeGuesses && AIOffer.shared.voice == true && AIConsent.shared.granted && self?.speak?.busy != true
                                      })
            store.onTasksChanged = { [weak sizing] in sizing?.soon() }
            return sizing
        }
        speak?.stop()
        speak = store.map { store in
            let speak = SpeakModel(backend: session.backend, store: store, router: router, toaster: toaster, clock: clock, prefs: prefs,
                                   // (With the sample tasks nobody speaks: a made-up voice.)
                                   simulated: launch.demo, online: !launch.offline)
            speak.onQuiet = { [weak sizing] in sizing?.soon() }
            router.openSpeak = { [weak speak] in speak?.open() }
            return speak
        }
        goals = session.accountID.map { id in
            let cache = launch.demo ? nil : GoalCache(directory: TaskCache.defaultDirectory, account: id)
            let goals = GoalStore(backend: session.backend, cache: cache)
            goals.onError = { [toaster] message, retry in
                if let retry { toaster.show(message, action: tr("Try again"), perform: retry) } else { toaster.show(message) }
            }
            goals.onUnauthorized = { [weak self] in self?.sessionEnded() }
            // The tasks tied to goals come along with the goals, and a deleted goal lets its tasks go.
            goals.onLinked = { [weak self] tasks, from, mark in self?.store?.absorb(tasks, from: from, mark: mark) }
            goals.tasksMark = { [weak self] in self?.store?.mark ?? 0 }
            goals.stepsTaken = { [weak self] in self?.store?.stepsTaken ?? [] }
            goals.onGone = { [weak self] id in
                self?.store?.restDays(ofGoal: id)
                self?.store?.letGo(of: id)
            }
            // (Reached before its last day, what was ahead of it has nothing to lead to.)
            goals.onReached = { [weak self] id, reached in
                if reached { self?.store?.restDays(ofGoal: id) } else { self?.store?.wakeDays(ofGoal: id) }
            }
            goals.runDay = { [weak self] task in
                // (One with no end isn't counted.)
                guard Run.Mark(task.id)?.endless == false, let run = self?.store?.run(of: task), let n = run.number(of: task.id) else { return nil }
                return RunWords.day(n, of: run.count)
            }
            // Nothing goes to the AI to plan before the person allows it: not even after a goal is saved.
            goals.mayPlan = { [weak self] in self?.plansSteps ?? false }
            return goals
        }
        habits = session.accountID.map { id in
            HabitStore(backend: session.backend, account: id, today: clock.today, defaults: launch.demo ? nil : defaults)
        }
        agent?.stop()
        agent = session.accountID.flatMap(makeAgent)
        obstacles = session.accountID.map { ObstacleStore(backend: session.backend, account: $0, defaults: launch.demo ? nil : defaults) }
        plans = session.accountID.map { _ in
            let plans = PlanStore(backend: session.backend) { [weak self] in (self?.waiting ?? 0) > 0 }
            plans.onUnauthorized = { [weak self] in self?.sessionEnded() }
            return plans
        }
        router.reset(today: clock.today)
    }

    /// The last day of a goal's run was ticked, in a list: the goal is reached.
    private func reached(_ run: Run) {
        guard let goals, let store, let goal = goals.goal(run.goalId), !goal.reached else { return }
        goals.update(goal.id, GoalPatch(reached: true))
        Haptics.success()
        toaster.show(tr("“{title}” is reached", ["title": TaskStore.quoted(goal.title)]), action: tr("Undo")) {
            goals.update(goal.id, GoalPatch(reached: false))
            if let last = run.done.last { store.setDone(last.id, false) }
        }
    }

    /// A goal's days were taken off, and it goes on without them: it was due on the last of them. Or they are back.
    private func given(_ run: Run, _ gone: Bool) {
        guard let goals, let ends = run.ends, let goal = goals.goal(run.goalId), !goal.reached else { return }
        if !gone { goals.update(goal.id, GoalPatch(due: .on(ends, .day))) } else if goal.due == ends { goals.update(goal.id, GoalPatch(due: .noRush)) }
    }

    /// What was missed of the things done on many days goes to their end, and their goals are due then.
    func settleRuns(today: DayKey) {
        guard let store, let goals else { return }
        store.settleRuns(today: today)
        for goal in goals.active {
            guard let ends = store.run(ofGoal: goal.id)?.ends, goal.due != ends else { continue }
            goals.update(goal.id, GoalPatch(due: .on(ends, .day)))
        }
    }

    private func makeAgent(_ account: String) -> Planner? {
        guard let store, let goals, let habits else { return nil }
        let agent = Planner(backend: session.backend, account: account, store: store, goals: goals, habits: habits, clock: clock, prefs: prefs, toaster: toaster,
                            defaults: launch.demo ? nil : defaults)
        agent.open = { [router] in router.tab == .agent && !router.sheetOpen && !router.focus && UIApplication.shared.applicationState == .active }
        agent.askAI = { [router] in router.askAI = .agent }
        agent.showPage = { [router] in router.open(.agent) }
        agent.onUnauthorized = { [weak self] in self?.sessionEnded() }
        return agent
    }

    /// Claude's size guesses may start (or start again): the setting was turned on, the server said it can, the person
    /// allowed the AI.
    func guessSizesSoon() {
        sizing?.soon()
    }

    /// What Analytics shows, and its AI summary is about.
    var analytics: AnalyticsPeriod {
        AnalyticsPeriod(account: session.accountID ?? "", period: router.period, offset: router.periodOffset(clock.today),
                        today: clock.today, weekStart: prefs.weekStart)
    }

    /// Whether the goals' weekly steps may be asked for: the server plans (it says so) and the person allowed the AI.
    var plansSteps: Bool {
        (AIOffer.shared.usage?.features?.goals ?? true) && AIConsent.shared.granted
    }

    /// Signs out once every change is on the server, trying for about five seconds to send what still waits. False: some
    /// couldn't be sent, and the person is still signed in (`signOutAnyway` then).
    @discardableResult
    func signOut() async -> Bool {
        let account = session.accountID
        guard await sendWaiting(for: .seconds(5)) else { return false }
        // (The session may have ended meanwhile, or somebody else signed in.)
        if session.accountID == account { signOutAnyway() }
        return true
    }

    /// Signs out whatever still waits: those changes stay on this device and go out when the same account signs in here
    /// again (as on the web). Nothing else of the account stays.
    func signOutAnyway() {
        agent?.forgetAll()
        store?.reset(keepingUnsent: true)
        goals?.reset(keepingUnsent: true)
        SummaryBook.shared.reset()
        session.signOut()
        accountChanged()
    }

    /// Signs out, or says that some changes couldn't be sent and lets the person decide.
    func askSignOut() {
        Task {
            guard await !signOut() else { return }
            toaster.show(tr("Some changes haven’t been saved yet."), action: tr("Sign out anyway")) { self.signOutAnyway() }
        }
    }

    /// Settings → Erase all data: every task, goal and summary, on the server first and then here, while the person stays
    /// signed in and this device's settings stay. It throws when the server couldn't be told, with nothing changed. Changes
    /// on their way are let finish before, so none of them brings a task back after.
    func eraseData() async throws {
        guard let account = session.accountID, let store, let goals else { return }
        async let tasksHeld: Void = store.hold()
        await goals.hold()
        await tasksHeld
        do {
            guard session.accountID == account else { throw APIError.unauthorized }
            try await session.backend.eraseData()
        } catch {
            // (Stores of an account that is no longer signed in stay still.)
            if session.accountID == account {
                if case APIError.unauthorized = error {
                    sessionEnded()
                } else {
                    store.release()
                    goals.release()
                }
            }
            throw error
        }
        guard session.accountID == account else { return }
        // A message's Undo mustn't bring back what is gone.
        toaster.dismiss()
        store.reset()
        goals.reset()
        obstacles?.reset()
        plans?.reset()
        SummaryBook.shared.reset()
        forgetWhatWasErased(account)
        emptyWidget()
        // (The page on screen asks anew: until it hears that there is nothing, it wouldn't say so.)
        Task { await store.refresh() }
    }

    /// What this device remembers, outside the stores, about tasks and goals that no longer exist. Whatever else comes to
    /// be remembered about them is forgotten here.
    private func forgetWhatWasErased(_ account: String) {
        speak?.stop()
        habits?.forget()
        agent?.forgetAll()
    }

    /// The server no longer takes the token (anywhere: the tasks, Usage, the export, deleting the account): back to the
    /// sign-in screen with a note. What's on the device stays, so unsent changes go out if the same account signs back in.
    func sessionEnded() {
        router.showSettings = false
        store?.close()
        goals?.close()
        session.expired()
        accountChanged()
    }

    /// The account is gone from the server: nothing of it stays on the device either (the web clears its own copies
    /// too): the tasks and goals kept here with their unsent changes, the summaries read this run (and any copies kept
    /// from before they lived on the server: `SummaryBook` drops those when it starts), the widget and the badge. Then
    /// the sign-in screen, without a note.
    func accountDeleted() {
        if let account = session.accountID { AIConsent.shared.forget(account: account) }
        agent?.forgetAll()
        store?.reset()
        goals?.reset()
        habits?.forget()
        obstacles?.reset()
        SummaryBook.shared.reset()
        AIOffer.shared.reset()
        session.signOut()
        accountChanged()
        session.notice = nil
    }

    /// Signed out (or the session ended): the widget stops showing tasks.
    private func clearWidget() {
        guard !launch.demo else { return }
        WidgetSnapshot(day: "", tasks: [], signedIn: false, accent: [], track: []).save()
        WidgetCenter.shared.reloadAllTimelines()
        AppBadge.set(0)
    }

    /// Everything was erased: today has no tasks.
    private func emptyWidget() {
        if var snapshot = WidgetSnapshot.load() {
            snapshot.tasks = []
            snapshot.save()
            WidgetCenter.shared.reloadAllTimelines()
        }
        AppBadge.set(0)
    }

    /// Back in the foreground: a new day may have started, and the server may have news.
    func becameActive() {
        clock.refresh()
        reminders.seen()
        reminders.soon()
        returnToFocus()
        speak?.becameActive()
        guard let store else { return }
        Task { await store.refresh() }
        if let goals { Task { await goals.load(today: clock.today, weekStart: prefs.weekStart, aiOffered: plansSteps) } }
        // Today's AI allowance may have changed elsewhere (the web, another day): the figure is asked for again.
        Task { await AIOffer.shared.refreshIfStale(session.backend, after: 30) }
        sizing?.wake()
    }

    func movedToBackground() {
        let speaking = speak?.movedToBackground() == true
        store?.flushAll()
        goals?.saveAll()
        sizing?.sleep()
        Task { await reminders.renew() }
        Refresh.ask()
        // What was said or changed last still goes out in the seconds iOS leaves the app, and a plan is finished.
        if speaking || agent?.working == true || waiting > 0 { Task { await sendWaiting(for: .seconds(25)) } }
    }

    /// Changes not yet on the server.
    private var waiting: Int { (store?.pendingCount ?? 0) + (goals?.pendingCount ?? 0) }

    // MARK: Outside the app

    /// Today as the widget shows it.
    func snapshot() -> WidgetSnapshot {
        let palette = AccentChoice.default.palette
        let hex = { (c: RGBA) in UInt32((c.red * 255).rounded()) << 16 | UInt32((c.green * 255).rounded()) << 8 | UInt32((c.blue * 255).rounded()) }
        return WidgetSnapshot(
            day: clock.today.description,
            tasks: TaskSorting.inOrder(store?.tasks(on: clock.today) ?? []).map { WidgetSnapshot.Item(title: $0.title, done: $0.done) },
            signedIn: true,
            accent: [hex(palette.accent.light), hex(palette.accent.dark)],
            track: [hex(palette.accentTrack.light), hex(palette.accentTrack.dark)]
        )
    }

    /// How many tasks the icon says are still open today.
    var badge: Int { prefs.showBadge ? store?.tasks(on: clock.today).count { !$0.done } ?? 0 : 0 }

    /// When the person wants to be told what.
    var wishes: ReminderPlan.Wishes {
        .init(morning: prefs.morning ? prefs.morningAt : nil, evening: prefs.evening ? prefs.eveningAt : nil, ahead: prefs.timed ? prefs.timedAhead : nil)
    }

    private func notes() -> [Reminder] {
        guard let store, wishes != .init() else { return [] }
        let due = Dictionary(grouping: goals?.active.filter { $0.dueKind == .day && store.run(ofGoal: $0.id) == nil } ?? [], by: \.due)
        return ReminderPlan(today: clock.today, now: .now, wishes: wishes, tasks: store.tasks(on:), places: Run.places(in: store.tasks.values), due: { due[$0] ?? [] }).make()
    }

    /// A note already on the screen says what is still so.
    private func stillSo(_ kind: Reminder.Kind, _ day: DayKey?, _ tasks: [String]) -> Bool {
        guard let store, day == clock.today else { return false }
        return kind == .timed ? tasks.allSatisfy { store.task($0)?.done == false && store.task($0)?.date == day } : store.tasks(on: clock.today).contains { !$0.done }
    }

    /// What the person may like to be told of.
    enum Offer {
        /// A goal's day that isn't ticked by the evening.
        case evening
        /// A task with a time in its words, at that minute of the day.
        case timed(at: Int)
        /// A round of Focus that is up.
        case round

        var name: String { switch self { case .evening: "evening"; case .timed: "timed"; case .round: "round" } }
    }

    /// Whether they would is asked where it is of use, as the thing comes up for the first time, and once: a word at the foot of the page
    /// that goes by itself. Only a yes brings iOS's own question.
    func offer(_ what: Offer) {
        let inFocus = if case .round = what { true } else { false }
        let has = switch what { case .evening: prefs.evening; case .timed: prefs.timed; case .round: reminders.permission == .allowed }
        guard !launch.uiTest, !has, reminders.permission != .denied, !prefs.offered.contains(what.name) else { return }
        Task {
            // (What has just been made is seen first; and what is open over the page, or being said, is let finish: twice in a row there is
            // nothing of the kind.)
            var calm = 0, waits = 0
            while calm < 2, waits < 60 {
                try? await Task.sleep(for: .milliseconds(700))
                waits += 1
                calm = toaster.current == nil && (inFocus ? router.focus : !router.covered) ? calm + 1 : 0
            }
            guard calm == 2, !prefs.offered.contains(what.name) else { return }
            prefs.offered.insert(what.name)
            let words = switch what {
            case .evening: tr("Remind you in the evening?")
            case .timed: prefs.timedAhead == 0 ? tr("Remind you then?") : prefs.timedAhead == 60 ? tr("Remind you an hour before?")
                : trn(prefs.timedAhead, "Remind you {n} minute before?", "Remind you {n} minutes before?")
            case .round: tr("Tell you when the time is up?")
            }
            toaster.show(words, action: tr("Yes|offer")) { [weak self] in Task { await self?.take(what) } }
        }
    }

    private func take(_ what: Offer) async {
        guard await reminders.ask() else { return }
        func said(_ minutes: Int) -> String { Dates.time(clock.today.date().addingTimeInterval(TimeInterval(minutes * 60))) }
        switch what {
        case .evening:
            prefs.evening = true
            toaster.show(tr("Every evening at {time}", ["time": said(prefs.eveningAt)]))
        case .timed(let at):
            prefs.timed = true
            toaster.show(tr("Reminder at {time}", ["time": said(max(0, at))]))
        case .round: break
        }
        reminders.soon()
    }

    /// A note was tapped, or answered where it stood.
    private func answered(_ answer: ReminderEar.Answer) async {
        guard let store else { return }
        clock.refresh()
        switch answer {
        case .open(let day, let task):
            router.closeAll()
            router.open(day.map { max($0, clock.today) } ?? clock.today)
            if let task, store.task(task) != nil { router.selectedTask = task }
        case .focus: openFocus()
        case .done(let ids):
            for id in ids where store.task(id)?.done == false { store.toggle(id) }
            await toldOutside()
        case .tomorrow(let ids):
            for id in ids where store.task(id)?.done == false { _ = store.moveTo(id, clock.today.adding(days: 1), today: clock.today) }
            await toldOutside()
        }
    }

    /// Something was done without the app on screen: the notes, the widget and the badge follow, and the server hears of it.
    private func toldOutside() async {
        await reminders.renew()
        snapshot().save()
        WidgetCenter.shared.reloadAllTimelines()
        AppBadge.set(badge)
        await sendWaiting(for: .seconds(20))
    }

    /// iOS woke the app for a moment: what was done elsewhere (on the web) is known here too.
    func refreshedAsleep() async {
        Refresh.ask()
        guard let store else { return }
        clock.refresh()
        await store.load(clock.today...clock.today.adding(days: ReminderPlan.days))
        await toldOutside()
    }

    /// Focus, on today: the tap on what it shows outside, or on the note that its round is up.
    func openFocus() {
        guard let store, !router.focus else { return }
        router.closeAll()
        router.startFocus(on: clock.today, hasOpen: store.tasks(on: clock.today).contains { !$0.done }, first: LiveFocus.shared.state?.id)
    }

    /// iOS ended the app while Focus was on: with its round still running, it goes on; otherwise nothing of it is left outside.
    private func returnToFocus() {
        guard !router.focus, let state = LiveFocus.shared.state else { return }
        if let round = state.round, round.upperBound > .now, store?.task(state.id) != nil { openFocus() } else { LiveFocus.shared.show(nil) }
    }

    /// Focus itself, while it is open: it does what its buttons outside ask.
    @ObservationIgnored var focusHere: ((FocusHand.Act, String) -> Void)?

    /// A button outside the app was pressed. With Focus gone (the app was started for this alone), the day itself is gone on with.
    private func focus(_ act: FocusHand.Act, _ task: String) async {
        if let focusHere {
            focusHere(act, task)
        } else if let store, var state = LiveFocus.shared.state {
            if act == .done, store.task(task)?.done == false { store.toggle(task) }
            let all = store.tasks(on: clock.today), open = TaskSorting.inOrder(all.filter { !$0.done })
            let at = open.firstIndex { $0.id == task }.map { $0 + 1 } ?? 0
            if let next = open.isEmpty ? nil : open[at % open.count] {
                (state.id, state.title, state.n, state.count) = (next.id, next.title, min(all.count - open.count + 1, all.count), all.count)
            } else {
                (state.finished, state.n, state.count) = (true, all.count, all.count)
            }
            LiveFocus.shared.show(state)
        }
        await LiveFocus.shared.settled()
        // (The button is done with as soon as the next task is there. The server hears of it after that, while iOS keeps the app awake.)
        let awake = UIApplication.shared.beginBackgroundTask()
        Task {
            await toldOutside()
            UIApplication.shared.endBackgroundTask(awake)
        }
    }

    /// Tries to send everything that waits (what was just said too: it becomes tasks first), for at most `limit`, while iOS
    /// keeps the app awake; whether it all got through.
    @discardableResult
    private func sendWaiting(for limit: Duration) async -> Bool {
        store?.sendNow()
        goals?.sendNow()
        guard waiting > 0 || speak?.unfinished == true || agent?.working == true else { return true }
        let app = UIApplication.shared
        var awake = UIBackgroundTaskIdentifier.invalid
        func rest() {
            guard awake != .invalid else { return }
            app.endBackgroundTask(awake)
            awake = .invalid
        }
        awake = app.beginBackgroundTask { rest() }
        defer { rest() }
        let end = ContinuousClock.now + limit
        while .now < end, speak?.unfinished == true || agent?.working == true || (waiting > 0 && (store?.isSending == true || goals?.isSending == true)) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return waiting == 0
    }
}
