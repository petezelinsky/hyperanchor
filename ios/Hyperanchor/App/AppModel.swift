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
/// `-accent graphite|blue|orange|green` and `-tab tasks|day|week|month|goals|roadmap|analytics` for tests and screenshots.
struct LaunchOptions {
    let demo: Bool
    let uiTest: Bool
    let signedOut: Bool
    let offline: Bool
    let today: DayKey?
    let appearance: Preferences.Appearance?
    let accent: AccentChoice?
    let tab: Router.Tab?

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
        accent = value("-accent").flatMap(AccentChoice.init)
        tab = value("-tab").flatMap { Router.Tab(argument: $0) }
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
    /// The signed-in account's goals, their suggested steps and the Roadmap; nil while signed out.
    private(set) var goals: GoalStore?
    /// Claude's guesses of how big tasks are.
    let sizes: SizeGuesser

    @ObservationIgnored private var account: String?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var network: NetworkMonitor?

    init(launch: LaunchOptions = LaunchOptions(ProcessInfo.processInfo.arguments)) {
        self.launch = launch
        clock = TodayClock(fixed: launch.today)
        let backend: Backend = launch.demo
            ? DemoBackend(today: clock.today, latency: launch.uiTest ? .milliseconds(30) : .milliseconds(150), offline: launch.offline)
            : HTTPBackend(baseURL: AppConfig.apiBaseURL)
        session = Session(backend: backend, keychain: launch.demo ? nil : Keychain(), signedIn: launch.demo && !launch.signedOut ? DemoBackend.user : nil)
        sizes = SizeGuesser(backend: backend)

        let suite: UserDefaults
        if launch.uiTest {
            suite = UserDefaults(suiteName: "app.hyperanchor.uitest")!
            suite.removePersistentDomain(forName: "app.hyperanchor.uitest")
        } else {
            suite = .standard
        }
        defaults = suite
        prefs = Preferences(defaults: suite)
        if let a = launch.appearance { prefs.appearance = a }
        if let a = launch.accent { prefs.accent = a }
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
            store.onError = { [toaster] message in toaster.show(message) }
            store.onUnauthorized = { [weak self] in
                // Keep the cache: unsent changes go out if the same account signs back in.
                self?.session.expired()
                self?.accountChanged()
            }
            return store
        }
        goals = store.map { tasks in
            let cache = launch.demo ? nil : GoalCache(directory: TaskCache.defaultDirectory, account: session.accountID ?? "")
            let clock = self.clock
            let made = GoalStore(backend: session.backend, cache: cache, tasks: tasks, defaults: defaults,
                                 today: { clock.today }, weekStart: { DayKey.weekStart }, ai: { AIOffer.shared.goals ?? true })
            made.onError = { [toaster] message in toaster.show(message) }
            made.onUnauthorized = { [weak self] in
                self?.session.expired()
                self?.accountChanged()
            }
            return made
        }
        sizes.reset()
        router.reset(today: clock.today)
    }

    func signOut() {
        store?.reset()
        goals?.reset()
        session.signOut()
        accountChanged()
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
        goals?.wake()
        // Today's AI allowance may have changed elsewhere (the web, another day): the figure is asked for again.
        Task { await AIOffer.shared.refreshIfStale(session.backend, after: 30) }
    }

    func movedToBackground() {
        store?.flushAll()
    }
}
