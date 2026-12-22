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
/// Agent's "out of tokens"), `-connected claude,cursor` (with `-demo`: the apps connected through the connector),
/// `-aiConsent ask|yes|no` (with `-demo`: the answer to the AI question for this launch; yes unless named, since the
/// demo's server is in memory and sends nothing anywhere), `-newcomer` (with `-demo`: an account with nothing in it yet,
/// never welcomed: the first visit) and `-settings [account|usage|claude|shortcuts]` (with `-demo`: Settings open at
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
    /// With `-demo`: the apps connected through the connector.
    let connected: [String]
    /// The demo's answer to the AI question (`.some(nil)`: asked); nil off the demo, where the person's own answer counts.
    let aiConsent: AIConsent.Answer??
    /// With `-demo`: an account with nothing in it yet, on its first visit.
    let newcomer: Bool
    /// With `-demo`: Settings open at launch, on this page.
    let settings: Router.SettingsPage?

    init(_ arguments: [String]) {
        func value(_ name: String) -> String? {
            guard let i = arguments.firstIndex(of: name), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        uiTest = arguments.contains("-uitest")
        demo = uiTest || arguments.contains("-demo")
        signedOut = arguments.contains("-signedOut")
        offline = arguments.contains("-offline")
        today = value("-today").flatMap(DayKey.init)
        appearance = value("-appearance").flatMap(Preferences.Appearance.init)
        tab = value("-tab").flatMap(Router.Tab.init)
        quickFocus = demo && arguments.contains("-quickFocus")
        speak = demo && arguments.contains("-speak")
        aiLeft = demo ? value("-aiLeft").flatMap { Int($0) } : nil
        connected = demo ? value("-connected")?.split(separator: ",").map(String.init) ?? [] : []
        newcomer = demo && arguments.contains("-newcomer")
        if demo, arguments.contains("-settings") {
            settings = switch value("-settings") {
            case "account": .account
            case "usage": .usage
            case "claude": .claude
            case "shortcuts": .shortcuts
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
    /// The signed-in account's tasks; nil while signed out.
    private(set) var store: TaskStore?
    /// The signed-in account's goals; nil while signed out.
    private(set) var goals: GoalStore?
    /// What its days are offered from the person's own history; nil while signed out.
    private(set) var habits: HabitStore?
    /// The signed-in account's agent (the Agent page, and the morning it starts by itself); nil while signed out.
    private(set) var agent: AgentModel?
    /// What Claude sees coming on the way to the account's goals (the Roadmap marks it); nil while signed out.
    private(set) var obstacles: ObstacleStore?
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
        let backend: Backend = launch.demo
            ? DemoBackend(today: clock.today, seed: !launch.newcomer, rich: !launch.uiTest, latency: launch.uiTest ? .milliseconds(30) : .milliseconds(150), offline: launch.offline)
            : HTTPBackend(baseURL: AppConfig.apiBaseURL)
        session = Session(backend: backend, keychain: launch.demo ? nil : Keychain(), signedIn: launch.demo && !launch.signedOut ? DemoBackend.user : nil)
        if let left = launch.aiLeft, let demo = backend as? DemoBackend {
            Task { await demo.setTokensLeft(left) }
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
        router = Router(today: clock.today, tab: launch.tab ?? .day)

        accountChanged()
        if let page = launch.settings { router.openSettings(page) }
        network = NetworkMonitor { [weak self] available in
            guard self?.launch.demo == false else { return }
            self?.store?.networkChanged(available: available)
            self?.goals?.networkChanged(available: available)
            self?.speak?.networkChanged(available: available)
            if available, Features.agent, AIOffer.shared.voice == true, let agent = self?.agent { Task { await agent.load() } }
        }
    }

    /// Call after signing in or out.
    func accountChanged() {
        guard session.accountID != account else { return }
        account = session.accountID
        if session.accountID == nil { clearWidget() }
        // This account's answer to the AI question on this device (nothing goes to the AI until it is yes).
        AIConsent.shared.use(account: session.accountID, defaults: defaults, fixed: launch.aiConsent)
        store = session.accountID.map { id in
            let cache = launch.demo ? nil : TaskCache(directory: TaskCache.defaultDirectory, account: id)
            let store = TaskStore(backend: session.backend, cache: cache)
            store.onError = { [toaster] message, retry in
                if let retry { toaster.show(message, action: "Try again", perform: retry) } else { toaster.show(message) }
            }
            // Keep the cache: unsent changes go out if the same account signs back in.
            store.onUnauthorized = { [weak self] in self?.sessionEnded() }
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
                                   simulated: launch.uiTest || launch.speak, online: !launch.offline)
            speak.onQuiet = { [weak sizing] in sizing?.soon() }
            router.openSpeak = { [weak speak] in speak?.open() }
            return speak
        }
        goals = session.accountID.map { id in
            let cache = launch.demo ? nil : GoalCache(directory: TaskCache.defaultDirectory, account: id)
            let goals = GoalStore(backend: session.backend, cache: cache)
            goals.onError = { [toaster] message, retry in
                if let retry { toaster.show(message, action: "Try again", perform: retry) } else { toaster.show(message) }
            }
            goals.onUnauthorized = { [weak self] in self?.sessionEnded() }
            // The tasks tied to goals come along with the goals, and a deleted goal lets its tasks go.
            goals.onLinked = { [weak self] tasks, from, mark in self?.store?.absorb(tasks, from: from, mark: mark) }
            goals.tasksMark = { [weak self] in self?.store?.mark ?? 0 }
            goals.stepsTaken = { [weak self] in self?.store?.stepsTaken ?? [] }
            goals.onGone = { [weak self] id in self?.store?.letGo(of: id) }
            // Nothing goes to the AI to plan before the person allows it: not even after a goal is saved.
            goals.mayPlan = { [weak self] in self?.plansSteps ?? false }
            return goals
        }
        habits = session.accountID.map { id in
            HabitStore(backend: session.backend, account: id, today: clock.today, defaults: launch.demo ? nil : defaults)
        }
        agent = session.accountID.map(makeAgent)
        obstacles = session.accountID.map { _ in ObstacleStore(backend: session.backend) }
        router.reset(today: clock.today)
    }

    private func makeAgent(_ account: String) -> AgentModel {
        let agent = AgentModel(backend: session.backend, account: account, defaults: defaults, toaster: toaster) { [clock] in clock.today }
        agent.onTask = { [weak self] task in self?.store?.absorb(task) }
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
            toaster.show("Some changes haven’t been saved yet.", action: "Sign out anyway") { self.signOutAnyway() }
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
        AgentModel.forget(account: account, defaults: defaults)
        agent?.onTask = { _ in }
        agent = makeAgent(account)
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
        store?.reset()
        goals?.reset()
        habits?.forget()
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
        speak?.becameActive()
        guard let store else { return }
        Task { await store.refresh() }
        if let goals { Task { await goals.load(today: clock.today, weekStart: prefs.weekStart, aiOffered: plansSteps) } }
        // Today's AI allowance may have changed elsewhere (the web, another day): the figure is asked for again.
        Task { await AIOffer.shared.refreshIfStale(session.backend, after: 30) }
        // The agent: a morning elsewhere meanwhile, and a chance for this one to start by itself.
        if Features.agent, AIOffer.shared.voice == true { agent?.becameActive() }
        sizing?.wake()
    }

    func movedToBackground() {
        let speaking = speak?.movedToBackground() == true
        store?.flushAll()
        goals?.saveAll()
        sizing?.sleep()
        // What was said or changed last still goes out in the seconds iOS leaves the app.
        if speaking || waiting > 0 { Task { await sendWaiting(for: .seconds(25)) } }
    }

    /// Changes not yet on the server.
    private var waiting: Int { (store?.pendingCount ?? 0) + (goals?.pendingCount ?? 0) }

    /// Tries to send everything that waits (what was just said too: it becomes tasks first), for at most `limit`, while iOS
    /// keeps the app awake; whether it all got through.
    @discardableResult
    private func sendWaiting(for limit: Duration) async -> Bool {
        store?.sendNow()
        goals?.sendNow()
        guard waiting > 0 || speak?.unfinished == true else { return true }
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
        while .now < end, speak?.unfinished == true || (waiting > 0 && (store?.isSending == true || goals?.isSending == true)) {
            try? await Task.sleep(for: .milliseconds(50))
        }
        return waiting == 0
    }
}
