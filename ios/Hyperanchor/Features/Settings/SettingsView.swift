import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings (SettingsSheet.tsx): a sheet on iPhone, a window on iPad. Sections are named, not painted: General
/// (appearance, accent, the first day of the week, the order of tasks, sounds, the app icon's badge, and the keyboard
/// shortcuts on iPad), Voice (the spoken language, where the server offers speaking tasks), Your data, and the account,
/// which opens one level down (deleting it lives there, at the very end). Privacy · Terms · Support and Sign out at the
/// foot. Every change applies at once. Opened on the keyboard shortcuts (`?`), that list is the first page.
struct SettingsView: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            page(router.settingsPage)
                .navigationDestination(for: Router.SettingsPage.self) { page($0) }
        }
        .environment(\.settingsMargin, sizeClass == .regular ? 24 : 16)
        .presentationBackground(.elevated)
        .tint(.ink)
    }

    @ViewBuilder
    private func page(_ page: Router.SettingsPage) -> some View {
        switch page {
        case .settings: GeneralSettings(user: user)
        case .account: AccountSettings(user: user)
        case .shortcuts: ShortcutsView()
        }
    }
}

/// The first page: General, Voice, Your data, Connected apps, Account; the foot.
private struct GeneralSettings: View {
    let user: AppUser
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(\.colorScheme) private var scheme
    @Environment(\.settingsMargin) private var margin
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var legal: URL?
    @State private var exporting = false
    @State private var exported: CSVFile?
    @State private var exportNote: String?
    private let offer = AIOffer.shared
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        @Bindable var prefs = prefs
        ScrollView {
            VStack(spacing: 0) {
                SettingsBand(title: "General")
                SettingsRow(title: "Appearance") {
                    // Until one is picked, the device's setting is the one shown.
                    SegmentedSwitch(label: "Appearance", options: [(Preferences.Appearance.light, "Light"), (.dark, "Dark")],
                                    selection: Binding(get: { prefs.appearance ?? (scheme == .dark ? .dark : .light) }, set: { prefs.appearance = $0 }),
                                    symbols: ["sun.max", "moon"], width: 176)
                        .accessibilityIdentifier("settings.appearance")
                }
                SettingsRow(title: "Accent", hint: "Today, progress and done tasks.") {
                    AccentSwatches(selection: $prefs.accent)
                        .accessibilityIdentifier("settings.accent")
                }
                SettingsRow(title: "Week starts on", hint: "In Week, Month and Progress.") {
                    SegmentedSwitch(label: "Week starts on", options: [(1, "Monday"), (0, "Sunday")], selection: $prefs.weekStart, width: 176)
                        .accessibilityIdentifier("settings.weekStart")
                }
                SettingsRow(title: "Task order", hint: prefs.sort == .manual ? "Yours: drag tasks to arrange them." : "Dragging is off while tasks are sorted.") {
                    SettingsPick(label: "Task order", options: TaskSort.options.map { ($0, $0.label) }, selection: $prefs.sort)
                        .accessibilityIdentifier("settings.order")
                }
                SettingsRow(title: "Sounds", hint: "A soft chime when the focus timer is up.") {
                    SegmentedSwitch(label: "Sounds", options: [(true, "On"), (false, "Off")], selection: $prefs.sounds, width: 176)
                        .accessibilityIdentifier("settings.sounds")
                }
                SettingsRow(title: "App icon badge", hint: "How many tasks are still open today.", last: !isPad) {
                    SegmentedSwitch(label: "App icon badge", options: [(true, "On"), (false, "Off")], selection: badge, width: 176)
                        .accessibilityIdentifier("settings.badge")
                }
                if isPad {
                    NavigationLink(value: Router.SettingsPage.shortcuts) {
                        SettingsGoRow(title: "Keyboard shortcuts")
                    }
                    .buttonStyle(RowPressStyle(radius: 0, pressed: .surface2))
                    .accessibilityIdentifier("settings.shortcuts")
                }

                if offer.voice == true {
                    SettingsBand(title: "Voice")
                    SettingsRow(title: "Spoken language", hint: languageHint, last: true) {
                        SettingsPick(label: "Spoken language",
                                     options: [(String?.none, offer.transcribe == true ? "Automatic" : "Automatic (\(SpokenLanguages.name(guess)))")]
                                        + SpokenLanguages.all().map { (Optional($0.tag), $0.name) },
                                     selection: $prefs.voiceLanguage,
                                     value: prefs.voiceLanguage.map(SpokenLanguages.name) ?? "Automatic",
                                     dividerAfterFirst: true)
                            .accessibilityIdentifier("settings.language")
                    }
                }

                SettingsBand(title: "Your data")
                SettingsRow(title: "Export tasks", hint: exportNote ?? "Every task, as a CSV file.", last: true) {
                    Button(action: export) {
                        Label(exporting ? "Preparing…" : "Download", systemImage: "arrow.down.to.line")
                    }
                    .buttonStyle(OutlineButtonStyle())
                    .disabled(exporting)
                    .accessibilityIdentifier("settings.export")
                }

                ConnectedAppsSection()

                SettingsBand(title: "Account")
                NavigationLink(value: Router.SettingsPage.account) {
                    SettingsGoRow(title: user.name, hint: user.email, last: true) { Avatar(user: user, size: 36) }
                }
                .buttonStyle(RowPressStyle(radius: 0, pressed: .surface2))
                .accessibilityLabel("Account: \(user.name), \(user.email)")
                .accessibilityIdentifier("settings.account")

                Text(verbatim: "Hyperanchor \(Self.version)")
                    .font(.token(Tokens.Typography.caption))
                    .foregroundStyle(.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, margin)
                    .padding(.top, 20)
                    .padding(.bottom, 12)
                    .accessibilityIdentifier("settings.version")

                if typeSize.isAccessibilitySize { foot }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { if !typeSize.isAccessibilitySize { foot } }
        .settingsChrome("Settings")
        .sheet(item: $legal) { SafariView(url: $0).ignoresSafeArea() }
        .fileExporter(isPresented: Binding(get: { exported != nil }, set: { if !$0 { exported = nil } }),
                      document: exported, contentType: .commaSeparatedText,
                      defaultFilename: "hyperanchor-tasks-\(clock.today.description)") { result in
            if case .failure = result { exportNote = "Couldn’t save the file. Try again." }
        }
    }

    /// Privacy · Terms · Support, and Sign out: one row while it fits, then Sign out under the links, then the links
    /// under each other too. Words are never broken. At accessibility sizes it ends the page instead of staying pinned.
    private var foot: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                links(stacked: false)
                Spacer(minLength: 0)
                signOut
            }
            VStack(alignment: .leading, spacing: 2) {
                links(stacked: false)
                signOut
            }
            VStack(alignment: .leading, spacing: 2) {
                links(stacked: true)
                signOut
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, margin)
        .padding(.vertical, 6)
        .background(.elevated)
        .hairline(.top)
    }

    private func links(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            link("Privacy", AppConfig.privacyURL)
            link("Terms", AppConfig.termsURL)
            link("Support", AppConfig.supportURL)
        }
        .fixedSize(horizontal: !stacked, vertical: false)
    }

    private var signOut: some View {
        Button {
            router.showSettings = false
            model.signOut()
        } label: {
            Label("Sign out", systemImage: Icon.signOut)
        }
        .buttonStyle(OutlineButtonStyle())
        .accessibilityIdentifier("settings.signOut")
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Button(title) { legal = url }
            .font(.token(Tokens.Typography.caption))
            .foregroundStyle(.ink3)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("settings.\(title.lowercased())")
    }

    /// On asks for permission first (and stays off if it isn't given).
    private var badge: Binding<Bool> {
        Binding(get: { prefs.showBadge }, set: { on in
            if on {
                Task { prefs.showBadge = await AppBadge.requestPermission() }
            } else {
                prefs.showBadge = false
                AppBadge.set(0)
            }
        })
    }

    /// The language a guess would pick: the script of the latest tasks among the device's languages.
    private var guess: String {
        SpokenLanguages.guess(store.tasks.values.sorted { $0.updatedAt > $1.updatedAt }.prefix(40).map(\.title))
    }

    private var languageHint: String {
        if prefs.voiceLanguage != nil { return "Always listens in this language." }
        if offer.transcribe == true { return "Worked out from what you say, mixed languages too." }
        return "Worked out from your tasks and your device: \(SpokenLanguages.name(guess)) right now."
    }

    private func export() {
        exporting = true
        exportNote = nil
        Task {
            defer { exporting = false }
            do {
                exported = CSVFile(data: try await model.session.backend.exportCSV())
            } catch APIError.offline {
                exportNote = "You’re offline. Export works when you’re back."
            } catch {
                exportNote = "Couldn’t export just now. Try again in a moment."
            }
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? ""
        let build = info["CFBundleVersion"] as? String ?? ""
        return build.isEmpty || build == short ? short : "\(short) (\(build))"
    }
}

/// Apps connected to Hyperanchor through its connector (Claude, for one), each with Disconnect, which stops it at once;
/// under them, how to connect Claude: the connector's address, to paste in Claude's settings (SettingsSheet.tsx).
private struct ConnectedAppsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.settingsMargin) private var margin
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var apps: [ConnectedApp] = []
    @State private var busy: String?
    @State private var failed = false
    @State private var copied = false
    private let address = AppConfig.apiBaseURL.appending(path: "mcp").absoluteString

    var body: some View {
        VStack(spacing: 0) {
            SettingsBand(title: "Connected apps")
            ForEach(apps) { app in
                SettingsRow(title: app.name, hint: hint(app)) {
                    Button(busy == app.id ? "Disconnecting…" : "Disconnect") { disconnect(app) }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(busy == app.id)
                        .accessibilityLabel("Disconnect \(app.name)")
                        .accessibilityIdentifier("settings.disconnect")
                }
            }
            if failed {
                Text("Couldn’t disconnect. Check your connection and try again.")
                    .font(.token(Tokens.Typography.footnote, weight: .medium))
                    .foregroundStyle(.redInk)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, margin)
                    .padding(.vertical, 10)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Connect Claude")
                    .font(.token(Tokens.Typography.body, weight: .medium))
                    .foregroundStyle(.ink)
                Text("In Claude, open Customize → Connectors, choose Add → Add custom connector, and paste this address.")
                    .font(.token(Tokens.Typography.caption))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Text(verbatim: address)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .background(Color.surface2, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
                        .accessibilityLabel("Connector address: \(address)")
                    Button(copied ? "Copied" : "Copy", action: copy)
                        .buttonStyle(OutlineButtonStyle())
                        .accessibilityIdentifier("settings.copyConnector")
                }
                .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, margin)
            .padding(.vertical, 10)
        }
        .task { await load() }
    }

    private func load() async {
        if let list = try? await model.session.backend.connections() { apps = list }
    }

    private func disconnect(_ app: ConnectedApp) {
        busy = app.id
        failed = false
        Task {
            defer { busy = nil }
            do {
                try await model.session.backend.disconnect(id: app.id)
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { apps.removeAll { $0.id == app.id } }
            } catch {
                failed = true
            }
        }
    }

    private func copy() {
        UIPasteboard.general.string = address
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
    }

    /// "Last used 9:41 AM" today, "Last used Dec 10" before; "Connected …" until it has been used.
    private func hint(_ app: ConnectedApp) -> String {
        let used = app.usedAt.flatMap(Self.date)
        guard let when = used ?? Self.date(app.connectedAt) else { return "" }
        let stamp = Calendar.current.isDateInToday(when) ? when.formatted(date: .omitted, time: .shortened) : when.formatted(.dateTime.month(.abbreviated).day())
        return used == nil ? "Connected \(stamp)" : "Last used \(stamp)"
    }

    private static func date(_ iso: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso)
    }
}

/// The CSV the server makes of every task, as a file to save.
struct CSVFile: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText]
    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension View {
    /// A Settings page: its name in the bar, a way to close, the window's color.
    func settingsChrome(_ title: String) -> some View {
        modifier(SettingsChrome(title: title))
    }
}

private struct SettingsChrome: ViewModifier {
    let title: String
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content
            .background(.elevated)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        router.showSettings = false
                    } label: {
                        Image(systemName: Icon.close)
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close")
                    .accessibilityIdentifier("settings.close")
                }
            }
    }
}
