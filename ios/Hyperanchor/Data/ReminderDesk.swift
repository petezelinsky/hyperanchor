import Observation
import UIKit
import UserNotifications

/// Lays out with iOS what the phone is to say by itself (`ReminderPlan`), and anew with every change of the tasks: iOS shows the notes
/// while the app sleeps, so one whose task was ticked, moved or deleted has to be taken back before. It asks iOS for the right to them
/// only when the person wants one.
@MainActor
@Observable
final class ReminderDesk {
    enum Permission { case unasked, allowed, denied }

    private(set) var permission = Permission.unasked
    /// The icon may have its badge (earlier versions asked for that alone).
    private(set) var badges = false
    /// What there is to say, as things stand now.
    @ObservationIgnored var plan: () -> [Reminder] = { [] }
    /// Whether a note that is still on the screen is still so.
    @ObservationIgnored var holds: (Reminder.Kind, DayKey?, [String]) -> Bool = { _, _, _ in true }

    @ObservationIgnored private let center = UNUserNotificationCenter.current()
    @ObservationIgnored private var waiting: Task<Void, Never>?
    /// The UI tests have none.
    @ObservationIgnored private let on: Bool

    init(on: Bool) {
        self.on = on
        guard on else { return }
        name()
        Task { await look() }
    }

    // MARK: Permission

    func look() async {
        guard on else { return }
        let now = await center.notificationSettings()
        let shows = [now.alertSetting, now.lockScreenSetting, now.notificationCenterSetting].contains(.enabled)
        badges = now.badgeSetting == .enabled
        permission = switch now.authorizationStatus {
        // (Allowed the badge alone, the person hasn't been asked about notes yet.)
        case .authorized, .provisional, .ephemeral: shows ? .allowed : UserDefaults.standard.bool(forKey: Self.askedKey) ? .denied : .unasked
        case .denied: .denied
        default: .unasked
        }
    }

    private static let askedKey = "notice.asked"

    /// iOS asks the person once; from then on this is their answer. (The icon's badge is asked for along with the notes.)
    @discardableResult
    func ask() async -> Bool {
        guard on else { return false }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        await look()
        return permission == .allowed
    }

    // MARK: Laying out

    /// The tasks changed: several changes in a row are one.
    func soon() {
        guard on else { return }
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { await self?.renew() }
        }
    }

    func renew() async {
        guard on else { return }
        await look()
        guard permission == .allowed else { return }
        let wanted = plan(), had = await center.pendingNotificationRequests().filter { Self.kind($0.identifier) != nil }
        let signs = Dictionary(had.map { ($0.identifier, $0.content.userInfo[Self.sign] as? String) }, uniquingKeysWith: { a, _ in a })
        let ids = Set(wanted.map(\.id))
        center.removePendingNotificationRequests(withIdentifiers: signs.keys.filter { !ids.contains($0) })
        for note in wanted where signs[note.id] != note.sign { try? await center.add(request(note)) }
        let shown = await center.deliveredNotifications().map(\.request).filter { request in
            guard let kind = Self.kind(request.identifier) else { return false }
            let info = request.content.userInfo
            return !holds(kind, (info[Self.day] as? String).flatMap(DayKey.init), info[Self.tasks] as? [String] ?? [])
        }
        center.removeDeliveredNotifications(withIdentifiers: shown.map(\.identifier))
    }

    /// The app is open: what was said is seen in it.
    func seen() {
        guard on else { return }
        center.removeAllDeliveredNotifications()
    }

    /// Nobody is signed in any more.
    func forgetAll() {
        guard on else { return }
        waiting?.cancel()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    private func request(_ note: Reminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = note.title
        content.body = note.body
        content.categoryIdentifier = note.answers.rawValue
        content.threadIdentifier = note.kind.rawValue
        content.userInfo = [Self.sign: note.sign, Self.day: note.day.description, Self.tasks: note.tasks]
        // Morning and evening come without a sound. What has its own minute comes as messages do: the phone's sound, or the vibration.
        if note.kind == .timed { content.sound = .default }
        let at = DateComponents(year: note.day.year, month: note.day.month, day: note.day.day, hour: note.minute / 60, minute: note.minute % 60)
        return UNNotificationRequest(identifier: note.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: at, repeats: false))
    }

    // MARK: A round of Focus

    /// A round is running and is up then; nil: none is. (In the app it says so itself; this is for a phone in the pocket.)
    func round(until end: Date?, minutes: Int, task: String?) {
        guard on else { return }
        center.removePendingNotificationRequests(withIdentifiers: [Self.round])
        center.removeDeliveredNotifications(withIdentifiers: [Self.round])
        guard let end, end.timeIntervalSinceNow > 1, permission == .allowed else { return }
        let content = UNMutableNotificationContent()
        content.title = trn(minutes, "{n} minute is up", "{n} minutes are up")
        content.body = task ?? ""
        content.sound = .default
        center.add(UNNotificationRequest(identifier: Self.round, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)))
    }

    // MARK: What can be answered

    nonisolated static let round = "round", done = "done", tomorrow = "tomorrow", tasks = "tasks", day = "day"
    private nonisolated static let sign = "sign"

    nonisolated static func kind(_ id: String) -> Reminder.Kind? { id.split(separator: ".").first.flatMap { Reminder.Kind(rawValue: String($0)) } }

    /// The buttons under a note, in the language on screen.
    func name() {
        guard on else { return }
        let done = UNNotificationAction(identifier: Self.done, title: tr("Done"), icon: .init(systemImageName: "checkmark"))
        let on = UNNotificationAction(identifier: Self.tomorrow, title: tr("Move to tomorrow"), icon: .init(systemImageName: "arrow.right"))
        let all = UNNotificationAction(identifier: Self.tomorrow, title: tr("All to tomorrow"), icon: .init(systemImageName: "arrow.right"))
        let buttons: [Reminder.Answers: [UNNotificationAction]] = [.task: [done, on], .day: [done], .rest: [all]]
        center.setNotificationCategories(Set(buttons.map { UNNotificationCategory(identifier: $0.key.rawValue, actions: $0.value, intentIdentifiers: []) }))
    }
}

/// iOS's side of it: a note that comes while the app is open, and one that was tapped or answered. (It may have started the app for
/// that, with nothing on screen.)
@MainActor
final class ReminderEar: NSObject, UNUserNotificationCenterDelegate {
    static let shared = ReminderEar()

    enum Answer: Sendable {
        case done([String]), tomorrow([String]), open(DayKey?, String?), focus
    }

    var answered: @MainActor (Answer) async -> Void = { _ in }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler show: @escaping (UNNotificationPresentationOptions) -> Void) {
        // The day is on the screen already, and Focus says itself that the time is up. A task's own time is said anywhere.
        show(ReminderDesk.kind(notification.request.identifier) == .timed ? [.banner, .list, .sound] : [])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler over: @escaping () -> Void) {
        let request = response.notification.request, info = request.content.userInfo
        let tasks = info[ReminderDesk.tasks] as? [String] ?? [], day = (info[ReminderDesk.day] as? String).flatMap(DayKey.init)
        let answer: Answer = switch response.actionIdentifier {
        case ReminderDesk.done: .done(tasks)
        case ReminderDesk.tomorrow: .tomorrow(tasks)
        default: request.identifier == ReminderDesk.round ? .focus : .open(day, tasks.count == 1 ? tasks.first : nil)
        }
        // (iOS wants to hear on the main thread that it is over.)
        nonisolated(unsafe) let over = over
        Task { @MainActor in
            await answered(answer)
            over()
        }
    }
}
