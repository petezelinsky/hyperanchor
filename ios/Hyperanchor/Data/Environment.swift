import Foundation
import Network
import Observation
import UIKit
import UserNotifications

/// Today's date, kept current: on returning to the app, at midnight and when the clock or time zone changes.
@MainActor
@Observable
final class TodayClock {
    private(set) var today: DayKey
    @ObservationIgnored private var midnight: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private let fixed: Bool

    /// `fixed` pins the date (UI tests and screenshots).
    init(fixed: DayKey? = nil) {
        today = fixed ?? .today()
        self.fixed = fixed != nil
        guard !self.fixed else { return }
        for name in [UIApplication.significantTimeChangeNotification, Notification.Name.NSSystemTimeZoneDidChange, Notification.Name.NSCalendarDayChanged] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        scheduleMidnight()
    }

    /// The person's hour (a pinned day is in its morning, as on Apple's pictures).
    var hour: Int { fixed ? 9 : DayKey.calendar.component(.hour, from: .now) }

    func refresh() {
        guard !fixed else { return }
        let now = DayKey.today()
        if now != today { today = now }
        scheduleMidnight()
    }

    private func scheduleMidnight() {
        midnight?.cancel()
        let next = today.adding(days: 1).date()
        midnight = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(1, next.timeIntervalSinceNow + 1)))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }
}

/// Reports when the device gains or loses a network connection.
final class NetworkMonitor: Sendable {
    private let monitor = NWPathMonitor()

    init(onChange: @escaping @MainActor @Sendable (Bool) -> Void) {
        monitor.pathUpdateHandler = { path in
            let available = path.status == .satisfied
            Task { @MainActor in onChange(available) }
        }
        monitor.start(queue: DispatchQueue(label: "app.hyperanchor.network"))
    }

    deinit { monitor.cancel() }
}

/// A short message at the bottom of the screen, optionally with Undo.
@MainActor
@Observable
final class Toaster {
    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let message: String
        let actionLabel: String?
        let action: (@MainActor () -> Void)?

        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    private(set) var current: Toast?
    @ObservationIgnored private var hide: Task<Void, Never>?

    func show(_ message: String, action: String? = nil, perform: (@MainActor () -> Void)? = nil) {
        let toast = present(message, action, perform)
        hide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(perform == nil ? 4 : 6))
            if !Task.isCancelled { self?.dismiss(toast) }
        }
    }

    /// A message that stays until it is acted on, or taken back with the id this answers (`dismiss`).
    func keep(_ message: String, action: String? = nil, perform: (@MainActor () -> Void)? = nil) -> UUID {
        present(message, action, perform)
    }

    private func present(_ message: String, _ action: String?, _ perform: (@MainActor () -> Void)?) -> UUID {
        let toast = Toast(message: message, actionLabel: action, action: perform)
        hide?.cancel()
        current = toast
        UIAccessibility.post(notification: .announcement, argument: action.map { tr("{message}. {action} available.", ["message": message, "action": $0]) } ?? message)
        return toast.id
    }

    func runAction() {
        let action = current?.action
        // (first, so that what the action has to say stays)
        dismiss()
        action?()
    }

    func dismiss() {
        hide?.cancel()
        current = nil
    }

    /// Takes back one message, if it is still the one shown.
    func dismiss(_ toast: UUID) {
        if current?.id == toast { dismiss() }
    }
}

/// Settings remembered on this device (as the web keeps them in localStorage): appearance, the first day of the week,
/// the task order, size guesses, the focus timer, the spoken language, the sidebar on iPad.
@MainActor
@Observable
final class Preferences {
    enum Appearance: String, CaseIterable, Identifiable {
        case light, dark
        var id: String { rawValue }
        var label: String { self == .light ? tr("Light") : tr("Dark") }
    }

    /// Light or Dark, once picked; until then (nil) the device's setting, as on the web.
    var appearance: Appearance? {
        didSet { defaults.set(appearance?.rawValue, forKey: "appearance") }
    }

    /// The first day of the week: 1 = Monday (the default), 0 = Sunday. In Week, Month and Analytics.
    var weekStart: Int {
        didSet {
            defaults.set(weekStart, forKey: "weekStart")
            DayKey.weekStart = weekStart
        }
    }

    /// The lengths the focus timer takes, in whole minutes (`FOCUS_MIN` and `FOCUS_MAX` on the web).
    static let focusRange = 1...180

    /// The focus timer's length in minutes (within `focusRange`, 25 by default), remembered once chosen.
    var focusMinutes: Int {
        didSet { defaults.set(focusMinutes, forKey: "focusMinutes") }
    }

    /// Whether Claude guesses how big tasks are from their titles (Settings → Size guesses; on until turned off).
    var sizeGuesses: Bool {
        didSet { defaults.set(sizeGuesses, forKey: "sizeGuesses") }
    }

    /// Whether Claude looks ahead at the goals for obstacles on the Roadmap (Settings → Mark obstacles on the Roadmap; on
    /// until turned off), the web's `readObstacles`.
    var obstacles: Bool {
        didSet { defaults.set(obstacles, forKey: "obstacles") }
    }

    /// The language speech is heard in ("ru"); nil: worked out from the person's tasks and the device.
    var voiceLanguage: String? {
        didSet { defaults.set(voiceLanguage, forKey: "voiceLanguage") }
    }

    /// iPad, a wide window (1024 points and more): the sidebar is hidden (its button or `[` brings it back).
    var sidebarHiddenWide: Bool {
        didSet { defaults.set(sidebarHiddenWide, forKey: "sidebarHidden") }
    }

    /// iPad, a narrower window (portrait, a split): the sidebar was asked for. There it starts out of the way, as on the
    /// web, and this answer is kept apart from the wide window's.
    var sidebarShownNarrow: Bool {
        didSet { defaults.set(sidebarShownNarrow, forKey: "sidebarShownNarrow") }
    }

    /// The window is narrower than 1024 points (MainView says): the sidebar goes by its narrow answer.
    var narrowSidebarWindow = false

    /// iPad: whether the sidebar is hidden in the window as wide as it is now; changing it changes that width's answer.
    var sidebarHidden: Bool {
        get { narrowSidebarWindow ? !sidebarShownNarrow : sidebarHiddenWide }
        set {
            if narrowSidebarWindow { sidebarShownNarrow = !newValue } else { sidebarHiddenWide = newValue }
        }
    }

    /// The first-run note with examples has been seen (or dismissed).
    var welcomed: Bool {
        didSet { defaults.set(welcomed, forKey: "welcomed") }
    }

    /// Today's open tasks as a badge on the app icon (like the web's tab title).
    var showBadge: Bool {
        didSet { defaults.set(showBadge, forKey: "showBadge") }
    }

    /// What the phone says by itself (Settings → Notifications), each thing off until it is asked for: the day ahead in the morning, what
    /// is left in the evening (when, in minutes after midnight), and a task with a time in its words, so many minutes before.
    var morning: Bool { didSet { defaults.set(morning, forKey: "notice.morning") } }
    var morningAt: Int { didSet { defaults.set(morningAt, forKey: "notice.morningAt") } }
    var evening: Bool { didSet { defaults.set(evening, forKey: "notice.evening") } }
    var eveningAt: Int { didSet { defaults.set(eveningAt, forKey: "notice.eveningAt") } }
    var timed: Bool { didSet { defaults.set(timed, forKey: "notice.timed") } }
    var timedAhead: Int { didSet { defaults.set(timedAhead, forKey: "notice.timedAhead") } }
    /// What is on the person's calendars stands over the day's tasks (Settings → Calendar), and the calendars left out.
    var calendar: Bool { didSet { defaults.set(calendar, forKey: "calendar") } }
    var calendarsHidden: [String] { didSet { defaults.set(calendarsHidden, forKey: "calendarsHidden") } }

    /// What of it the person was asked about already, once each (`AppModel.offer`).
    var offered: Set<String> { didSet { defaults.set(offered.sorted(), forKey: "notice.offered") } }

    /// iPad: the AI summary beside Analytics was left open, and how wide its edge was dragged to.
    var summaryOpen: Bool {
        didSet { defaults.set(summaryOpen, forKey: "summaryOpen") }
    }
    var summaryWidth: CGFloat {
        didSet { defaults.set(Double(summaryWidth), forKey: "summaryWidth") }
    }

    /// iPad: how wide the Roadmap's panel was pulled (nil: as wide as it is by itself).
    var roadmapWidth: CGFloat? {
        didSet { defaults.set(roadmapWidth.map(Double.init), forKey: "roadmapWidth") }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "")
        showBadge = defaults.bool(forKey: "showBadge")
        weekStart = defaults.object(forKey: "weekStart") as? Int == 0 ? 0 : 1
        focusMinutes = (defaults.object(forKey: "focusMinutes") as? Int).flatMap { Self.focusRange.contains($0) ? $0 : nil } ?? 25
        sizeGuesses = defaults.object(forKey: "sizeGuesses") as? Bool ?? true
        obstacles = defaults.object(forKey: "obstacles") as? Bool ?? true
        voiceLanguage = defaults.string(forKey: "voiceLanguage")
        sidebarHiddenWide = defaults.bool(forKey: "sidebarHidden")
        sidebarShownNarrow = defaults.bool(forKey: "sidebarShownNarrow")
        welcomed = defaults.bool(forKey: "welcomed")
        morning = defaults.bool(forKey: "notice.morning")
        morningAt = defaults.object(forKey: "notice.morningAt") as? Int ?? 9 * 60
        evening = defaults.bool(forKey: "notice.evening")
        eveningAt = defaults.object(forKey: "notice.eveningAt") as? Int ?? 20 * 60
        timed = defaults.bool(forKey: "notice.timed")
        timedAhead = defaults.object(forKey: "notice.timedAhead") as? Int ?? 15
        calendar = defaults.bool(forKey: "calendar")
        calendarsHidden = defaults.stringArray(forKey: "calendarsHidden") ?? []
        offered = Set(defaults.stringArray(forKey: "notice.offered") ?? [])
        summaryOpen = defaults.bool(forKey: "summaryOpen")
        let width = CGFloat(defaults.double(forKey: "summaryWidth"))
        summaryWidth = SummaryWidth.range.contains(width) ? width : SummaryWidth.usual
        roadmapWidth = (defaults.object(forKey: "roadmapWidth") as? Double).map { CGFloat($0) }
        DayKey.weekStart = weekStart
    }
}

/// The app icon's badge: how many tasks are still open today.
@MainActor
enum AppBadge {
    static func set(_ count: Int) {
        UNUserNotificationCenter.current().setBadgeCount(count)
    }
}
