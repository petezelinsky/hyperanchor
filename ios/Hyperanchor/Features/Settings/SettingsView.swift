import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings (SettingsSheet.tsx): a sheet on iPhone, a window on iPad. Sections are named, not painted: General
/// (appearance, the first day of the week, the AI features and Claude's size guesses where the server offers them,
/// sounds, the app icon's badge, and the keyboard shortcuts on iPad; the order of tasks is on the day itself, as on the
/// web), Voice (the spoken language, only where the device listens itself: the server's speech model hears
/// the language, and a mix of them), Your data, Connections (Claude: how to connect it, one level
/// down) and the account,
/// which opens one level down (deleting it lives there, at the very end). Privacy · Terms · Support and Sign out at the
/// foot. Every change applies at once, except turning the AI on: that asks first, saying what goes where (AIConsent).
/// Opened on the keyboard shortcuts (`?`), that list is the first page.
struct SettingsView: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var connections = Connections()

    var body: some View {
        NavigationStack {
            page(router.settingsPage)
                .navigationDestination(for: Router.SettingsPage.self) { page($0) }
        }
        .environment(connections)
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
        case .claude: ClaudeSettings()
        }
    }
}

/// The first page: General, Voice, Your data, Connections, Account; the foot.
private struct GeneralSettings: View {
    let user: AppUser
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(Connections.self) private var connections
    @Environment(\.colorScheme) private var scheme
    @Environment(\.settingsMargin) private var margin
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var legal: URL?
    @State private var exporting = false
    @State private var exported: CSVFile?
    @State private var exportNote: String?
    /// The AI question, asked when the AI features are turned on.
    @State private var askingAI = false
    private let offer = AIOffer.shared
    private let consent = AIConsent.shared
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
                SettingsRow(title: "Week starts on", hint: "In Week, Month and Analytics.") {
                    SegmentedSwitch(label: "Week starts on", options: [(1, "Monday"), (0, "Sunday")], selection: $prefs.weekStart, width: 176)
                        .accessibilityIdentifier("settings.weekStart")
                }
                // Only where the server offers the AI (it has the key); turning it on asks first.
                if offer.voice == true {
                    SettingsRow(title: "AI features", hint: "Size guesses, Speak, Plan with AI and AI summary send your words to Claude, by Anthropic, or to OpenAI.") {
                        SegmentedSwitch(label: "AI features", options: [(true, "On"), (false, "Off")], selection: aiFeatures, width: 176)
                            .accessibilityIdentifier("settings.ai")
                    }
                }
                // Only where Claude may guess: the AI is offered and allowed.
                if offer.voice == true, consent.granted {
                    SettingsRow(title: "Size guesses", hint: "Claude guesses how big tasks are from their titles. Your pick always wins.") {
                        SegmentedSwitch(label: "Size guesses", options: [(true, "On"), (false, "Off")], selection: $prefs.sizeGuesses, width: 176)
                            .accessibilityIdentifier("settings.sizeGuesses")
                    }
                    SettingsRow(title: "Obstacles", hint: "Claude looks ahead at your goals and marks on the Roadmap what may get in the way.") {
                        SegmentedSwitch(label: "Obstacles", options: [(true, "On"), (false, "Off")], selection: $prefs.obstacles, width: 176)
                            .accessibilityIdentifier("settings.obstacles")
                    }
                }
                SettingsRow(title: "Sounds", hint: "A soft chime when the focus timer is up.") {
                    SegmentedSwitch(label: "Sounds", options: [(true, "On"), (false, "Off")], selection: sounds, width: 176)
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

                // Heard on the server, the language needs no setting: the model hears it, and a mix of them.
                if offer.voice == true, offer.transcribe != true {
                    SettingsBand(title: "Voice")
                    SettingsRow(title: "Spoken language", hint: languageHint, last: true) {
                        SettingsPick(label: "Spoken language",
                                     options: [(String?.none, "Automatic (\(SpokenLanguages.name(guess)))")]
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

                SettingsBand(title: "Connections")
                NavigationLink(value: Router.SettingsPage.claude) {
                    SettingsGoRow(title: "Claude", hint: "Plan your day and add tasks from a chat.", trail: connections.connected ? "Connected" : nil,
                                  wraps: true, last: true) { ClaudeTile() }
                }
                .buttonStyle(RowPressStyle(radius: 0, pressed: .surface2))
                .accessibilityIdentifier("settings.claude")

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
        .aiQuestion(isPresented: $askingAI)
        .task { await connections.load(model.session.backend) }
        .sheet(item: $legal) { SafariView(url: $0).ignoresSafeArea() }
        .fileExporter(isPresented: Binding(get: { exported != nil }, set: { if !$0 { exported = nil } }),
                      document: exported, contentType: .commaSeparatedText,
                      defaultFilename: "hyperanchor-tasks-\(clock.today.description)") { result in
            if case .failure = result { exportNote = "Couldn’t save the file. Try again." }
        }
    }

    /// Privacy · Terms · Support, and Sign out on iPhone (on iPad it is the account panel's last line, as on the web): one
    /// row while it fits, then Sign out under the links, then the links under each other too. Words are never broken. At
    /// accessibility sizes it ends the page instead of staying pinned. Each link answers in a 44-point square at least,
    /// 10 points from the next.
    private var foot: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                links(stacked: false)
                Spacer(minLength: 0)
                if !isPad { signOut }
            }
            VStack(alignment: .leading, spacing: 2) {
                links(stacked: false)
                if !isPad { signOut }
            }
            VStack(alignment: .leading, spacing: 2) {
                links(stacked: true)
                if !isPad { signOut }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, margin)
        .padding(.vertical, 6)
        .background(.elevated)
        .hairline(.top)
    }

    private func links(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            link("Privacy", AppConfig.privacyURL, stacked: stacked)
            link("Terms", AppConfig.termsURL, stacked: stacked)
            link("Support", AppConfig.supportURL, stacked: stacked)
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

    private func link(_ title: String, _ url: URL, stacked: Bool) -> some View {
        Button { legal = url } label: {
            Text(title)
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                // In a row a short word sits in the middle of its square; under each other they line up on the left.
                .frame(minWidth: 44, minHeight: 44, alignment: stacked ? .leading : .center)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("settings.\(title.lowercased())")
    }

    /// On asks first, saying what goes where (and stays off unless allowed); Off applies at once.
    private var aiFeatures: Binding<Bool> {
        Binding(get: { consent.granted }, set: { on in
            if on { askingAI = true } else { consent.decline() }
        })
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
        return "Worked out from your tasks and your device: \(SpokenLanguages.name(guess)) right now."
    }

    /// Turning sounds on lets you hear what it is like.
    private var sounds: Binding<Bool> {
        Binding(get: { prefs.sounds }, set: { on in
            prefs.sounds = on
            if on { Chime.shared.play() }
        })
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
            } catch APIError.unauthorized {
                model.sessionEnded()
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
