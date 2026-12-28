import SwiftUI
import UIKit

/// Settings → Notifications: what the phone may say by itself. Each has a card of its own: its switch, and once it is on, when. The first
/// one turned on asks iOS; where the person said no there, the page says so, with the way.
struct NotificationsSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.settingsMargin) private var margin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    private var desk: ReminderDesk { model.reminders }
    private var allowed: Bool { desk.permission == .allowed }

    var body: some View {
        @Bindable var prefs = prefs
        ScrollView {
            VStack(spacing: 12) {
                if desk.permission == .denied { refused.transition(.opacity) }
                card(tr("In the morning"), \.morning, id: "morning", hint: tr("Your tasks for the day")) {
                    SettingsRow(title: tr("Time"), last: true) { TimeOfDay(label: tr("In the morning"), minutes: $prefs.morningAt) }
                }
                card(tr("In the evening"), \.evening, id: "evening", hint: tr("What is still open")) {
                    SettingsRow(title: tr("Time"), last: true) { TimeOfDay(label: tr("In the evening"), minutes: $prefs.eveningAt) }
                }
                card(tr("Before a task"), \.timed, id: "timed", hint: tr("Like “Dentist at 10:00”")) {
                    SettingsRow(title: tr("How early"), last: true) {
                        SettingsPick(label: tr("How early"), options: Self.ahead.map { ($0, Self.words($0)) }, selection: $prefs.timedAhead)
                            .accessibilityIdentifier("settings.timedAhead")
                    }
                }
                VStack(spacing: 0) {
                    SettingsSwitchRow(title: tr("App icon badge"), isOn: Binding(get: { prefs.showBadge && desk.badges }, set: { on in turn(\.showBadge, on) }), id: "settings.badge", last: true)
                }
                .settingsCard()
            }
            .padding(.horizontal, margin)
            .padding(.top, 4)
            .padding(.bottom, 24)
            .animation(Motion.choose(Motion.settle, reduceMotion: reduceMotion), value: [prefs.morning, prefs.evening, prefs.timed, desk.permission == .denied, allowed, desk.badges])
        }
        .scrollBounceBehavior(.basedOnSize)
        .settingsChrome(tr("Notifications"))
        .task(id: scenePhase) { if scenePhase == .active { await desk.look() } }
        .onChange(of: model.wishes) { _, _ in desk.soon() }
    }

    /// One kind of note: on or off, and when.
    private func card(_ title: String, _ kind: ReferenceWritableKeyPath<Preferences, Bool>, id: String, hint: String, @ViewBuilder when: () -> some View) -> some View {
        let on = prefs[keyPath: kind] && allowed
        return VStack(spacing: 0) {
            SettingsRow(title: title, hint: hint, last: !on, stacksFrom: nil) {
                Toggle(isOn: Binding(get: { on }, set: { turn(kind, $0) })) { Text(title) }
                    .appSwitch(label: false)
                    .padding(.trailing, 2)
                    .accessibilityIdentifier("settings.\(id)")
            }
            if on { when().transition(.opacity) }
        }
        .settingsCard()
        .geometryGroup()
    }

    private var refused: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsRow(title: tr("Turned off in iOS Settings"), last: true) {
                Button(tr("Turn on")) {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                .buttonStyle(OutlineButtonStyle())
                .accessibilityIdentifier("settings.notificationsOff")
            }
        }
        .settingsCard()
    }

    /// (Where iOS says no, the switch goes back, and the page says why.)
    private func turn(_ kind: ReferenceWritableKeyPath<Preferences, Bool>, _ on: Bool) {
        let badge = kind == \.showBadge
        guard on, !(badge ? desk.badges : allowed) else {
            prefs[keyPath: kind] = on
            // (Allowed the badge alone before, iOS now hears of the rest, the sound too. It asks the person nothing twice.)
            if on { Task { await desk.ask() } }
            return
        }
        Task {
            let yes = await desk.ask()
            guard badge ? desk.badges : yes else { return }
            prefs[keyPath: kind] = true
            desk.soon()
        }
    }

    private static let ahead = [0, 5, 15, 30, 60]

    private static func words(_ minutes: Int) -> String {
        switch minutes {
        case 0: tr("At the time")
        case 60: tr("1 hour before")
        default: tr("{n} min before", ["n": num(minutes)])
        }
    }
}

/// A time of day, in iOS's own small field: a tap opens its wheels.
private struct TimeOfDay: View {
    let label: String
    @Binding var minutes: Int

    var body: some View {
        let midnight = DayKey(year: 2026, month: 1, day: 1).date()
        DatePicker(label, selection: Binding(get: { midnight.addingTimeInterval(TimeInterval(minutes * 60)) },
                                             set: { minutes = max(0, min(1439, Int($0.timeIntervalSince(midnight) / 60))) }), displayedComponents: .hourAndMinute)
            .labelsHidden()
            .datePickerStyle(.compact)
            .tint(.ink)
            .environment(\.locale, Self.locale)
    }

    /// In the app's language, twelve hours or twenty-four as the device has it.
    private static var locale: Locale {
        var words = Locale.Components(locale: Language.shared.current.locale)
        words.hourCycle = Locale.current.hourCycle
        return Locale(components: words)
    }
}
