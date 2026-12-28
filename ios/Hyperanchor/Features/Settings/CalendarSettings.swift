import EventKitUI
import SwiftUI

/// Settings → Calendar: whether the day shows what is on the person's calendars, and which of them.
struct CalendarSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.settingsMargin) private var margin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var choosing = false

    private var desk: CalendarDesk { model.calendar }
    private var on: Bool { prefs.calendar && desk.permission == .allowed }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if desk.permission == .denied {
                    VStack(spacing: 0) {
                        SettingsRow(title: tr("Turned off in iOS Settings"), last: true) {
                            Button(tr("Turn on")) { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }
                                .buttonStyle(OutlineButtonStyle())
                        }
                    }
                    .settingsCard()
                    .padding(.bottom, 12)
                }
                VStack(spacing: 0) {
                    SettingsSwitchRow(title: tr("Events over the day’s tasks"), isOn: Binding(get: { on }, set: turn), id: "settings.calendar.on", last: !on)
                    if on {
                        Button { choosing = true } label: { SettingsGoRow(title: tr("Calendars"), trail: chosen) }
                            .buttonStyle(SettingsGoStyle(last: true))
                            .accessibilityIdentifier("settings.calendars")
                            .transition(.opacity)
                    }
                }
                .settingsCard()
            }
            .padding(.horizontal, margin)
            .padding(.top, 4)
            .animation(Motion.choose(Motion.settle, reduceMotion: reduceMotion), value: [on, desk.permission == .denied])
            SettingsNote(text: tr("Apple, Google and Outlook calendars, as this device has them. They are read here and sent nowhere."))
        }
        .scrollBounceBehavior(.basedOnSize)
        .settingsChrome(tr("Calendar"))
        .onChange(of: scenePhase, initial: true) { _, now in if now == .active { desk.look() } }
        .sheet(isPresented: $choosing) {
            CalendarChooser(store: desk.store, hidden: Set(prefs.calendarsHidden)) { hidden in
                prefs.calendarsHidden = hidden.sorted()
                desk.forget()
            }
            .ignoresSafeArea()
        }
    }

    private var chosen: String {
        guard !desk.samples else { return tr("All|calendars") }
        let all = desk.store.calendars(for: .event), hidden = Set(prefs.calendarsHidden), left = all.count { !hidden.contains($0.calendarIdentifier) }
        return left == all.count ? tr("All|calendars") : num(left)
    }

    private func turn(_ on: Bool) {
        guard on else {
            prefs.calendar = false
            return desk.forget()
        }
        Task {
            if desk.permission != .allowed { await desk.ask() }
            if desk.permission == .allowed { prefs.calendar = true }
        }
    }
}

/// iOS's own list of the calendars, each with a tick.
private struct CalendarChooser: UIViewControllerRepresentable {
    let store: EKEventStore
    let hidden: Set<String>
    let done: (Set<String>) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UINavigationController {
        let page = EKCalendarChooser(selectionStyle: .multiple, displayStyle: .allCalendars, entityType: .event, eventStore: store)
        page.selectedCalendars = Set(store.calendars(for: .event).filter { !hidden.contains($0.calendarIdentifier) })
        page.showsDoneButton = true
        page.delegate = context.coordinator
        return UINavigationController(rootViewController: page)
    }

    func updateUIViewController(_ page: UINavigationController, context: Context) {}
    func makeCoordinator() -> Hand { Hand(store: store) { hidden in done(hidden); dismiss() } }

    @MainActor
    final class Hand: NSObject, @preconcurrency EKCalendarChooserDelegate {
        let store: EKEventStore, end: (Set<String>) -> Void
        init(store: EKEventStore, end: @escaping (Set<String>) -> Void) { (self.store, self.end) = (store, end) }

        func calendarChooserDidFinish(_ chooser: EKCalendarChooser) {
            let kept = Set(chooser.selectedCalendars.map(\.calendarIdentifier))
            end(Set(store.calendars(for: .event).map(\.calendarIdentifier)).subtracting(kept))
        }
    }
}
