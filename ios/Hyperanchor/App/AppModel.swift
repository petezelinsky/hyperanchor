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
/// `-tab day|week|month|goals|roadmap|analytics`, and `-quickFocus` (with `-demo`: the focus timer's minutes last a
/// second) for tests and screenshots.
struct LaunchOptions {
    let demo: Bool
    let uiTest: Bool
    let signedOut: Bool
    let offline: Bool
    let today: DayKey?
    let appearance: Preferences.Appearance?
    let tab: Router.Tab?
    let quickFocus: Bool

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

    @ObservationIgnored private var account: String?
    @ObservationIgnored private var network: NetworkMonitor?
    /// Claude's size guesses for the account's tasks that have none, in the background.
    @ObservationIgnored private var sizing: SizeGuessing?

    init(launch: LaunchOptions = LaunchOptions(ProcessInfo.processInfo.arguments)) {
        self.launch = launch
        clock = TodayClock(fixed: launch.today)
        if launch.quickFocus { FocusClock.minute = 1 }
        let backend: Backend = launch.demo
            ? DemoBackend(today: clock.today, latency: launch.uiTest ? .milliseconds(30) : .milliseconds(150), offline: launch.offline)
            : HTTPBackend(baseURL: AppConfig.apiBaseURL)
        session = Session(backend: backend, keychain: launch.demo ? nil : Keychain(), signedIn: launch.demo && !launch.signedOut ? DemoBackend.user : nil)

        let defaults: UserDefaults
        if launch.uiTest {
            defaults = UserDefaults(suiteName: "app.hyperanchor.uitest")!
            defaults.removePersistentDomain(forName: "app.hyperanchor.uitest")
        } else {
            defaults = .standard
        }
        prefs = Preferences(defaults: defaults)
        if let a = launch.appearance { prefs.appearance = a }
        router = Router(today: clock.today, tab: launch.tab ?? .day)

        accountChanged()
        network = NetworkMonitor { [weak self] available in
            guard self?.launch.demo == false else { return }
            self?.store?.networkChanged(available: available)
            self?.goals?.networkChanged(available: available)
        }
    }

    /// Call after signing in or out.
    func accountChanged() {
        guard session.accountID != account else { return }
        account = session.accountID
        if session.accountID == nil { clearWidget() }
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
            // Where the server can (it has the key speaking uses, as the web asks), unless turned off in Settings.
            let sizing = SizeGuessing(backend: session.backend, store: store, today: { [clock] in clock.today },
                                      allowed: { [prefs] in prefs.sizeGuesses && AIOffer.shared.voice == true })
            store.onTasksChanged = { [weak sizing] in sizing?.soon() }
            return sizing
        }
        goals = session.accountID.map { id in
            let cache = launch.demo ? nil : GoalCache(directory: TaskCache.defaultDirectory, account: id)
            let goals = GoalStore(backend: session.backend, cache: cache)
            goals.onError = { [toaster] message, retry in
                if let retry { toaster.show(message, action: "Try again", perform: retry) } else { toaster.show(message) }
            }
            goals.onUnauthorized = { [weak self] in self?.sessionEnded() }
            // The tasks tied to goals come along with the goals, and a deleted goal lets its tasks go.
            goals.onLinked = { [weak self] tasks in self?.store?.absorb(tasks) }
            goals.onGone = { [weak self] id in self?.store?.letGo(of: id) }
            return goals
        }
        router.reset(today: clock.today)
    }

    /// Claude's size guesses may start (or start again): the setting was turned on, the server said it can.
    func guessSizesSoon() {
        sizing?.soon()
    }

    func signOut() {
        store?.reset()
        goals?.reset()
        session.signOut()
        accountChanged()
    }

    /// The server no longer takes the token (anywhere: the tasks, Usage, the export, deleting the account): back to the
    /// sign-in screen with a note. What's on the device stays, so unsent changes go out if the same account signs back in.
    func sessionEnded() {
        router.showSettings = false
        router.showUsage = false
        session.expired()
        accountChanged()
    }

    /// The account is gone from the server: nothing of it stays on the device either (the web clears its own copies
    /// too): the tasks and goals kept here with their unsent changes, the summaries kept from before they lived on the
    /// server, the widget and the badge. Then the sign-in screen, without a note.
    func accountDeleted() {
        let id = session.accountID
        store?.reset()
        goals?.reset()
        if let id {
            let defaults = UserDefaults.standard
            for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("summary:\(id):") {
                defaults.removeObject(forKey: key)
            }
        }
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

    /// Back in the foreground: a new day may have started, and the server may have news.
    func becameActive() {
        clock.refresh()
        guard let store else { return }
        Task { await store.refresh() }
        if let goals { Task { await goals.load(today: clock.today, weekStart: prefs.weekStart, aiOffered: AIOffer.shared.usage?.features?.goals ?? true) } }
        // Today's AI allowance may have changed elsewhere (the web, another day): the figure is asked for again.
        Task { await AIOffer.shared.refreshIfStale(session.backend, after: 30) }
        sizing?.wake()
    }

    func movedToBackground() {
        store?.flushAll()
        sizing?.sleep()
    }
}
