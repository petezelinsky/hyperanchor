import BackgroundTasks
import SwiftUI
import UserNotifications

@main
struct HyperanchorApp: App {
    @State private var model: AppModel

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        // (Before the app has finished starting: a note that was answered may be what started it.)
        UNUserNotificationCenter.current().delegate = ReminderEar.shared
        SheetBar.dress()
        KeyboardRide.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        .commands { AppCommands(model: model) }
        .backgroundTask(.appRefresh(Refresh.id)) { await model.refreshedAsleep() }
    }
}

/// iOS wakes the app for a few seconds now and then, when it sees fit: a task ticked on the web is then not asked about in the evening,
/// and the widget knows of it.
enum Refresh {
    static let id = "app.hyperanchor.refresh"

    static func ask() {
        let request = BGAppRefreshTaskRequest(identifier: id)
        request.earliestBeginDate = .now + 45 * 60
        try? BGTaskScheduler.shared.submit(request)
    }
}
