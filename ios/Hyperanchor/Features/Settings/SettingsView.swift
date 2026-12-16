import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings (SettingsSheet.tsx): one quiet sheet of plain rows under small names, every change applied at once; the
/// whole screen on iPhone, a window of its own on iPad. General (appearance, the accent, the spoken language, the first
/// day of the week, the order of tasks, sounds, the app icon's badge), Claude (Hyperanchor in Claude, one level down)
/// and the account, one level down too: the name, the tasks as a file, signing out and, last, deleting it. Privacy ·
/// Terms · Support at the foot, the keyboard shortcuts beside them on iPad, the version under them. Opened on the
/// keyboard shortcuts (`?`), that list is the first page.
struct SettingsView: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @State private var connections = Connections()

    var body: some View {
        NavigationStack {
            page(router.settingsPage)
                .navigationDestination(for: Router.SettingsPage.self) { page($0) }
        }
        .environment(connections)
        .settingsLayout()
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

/// The first page: General, Claude, Account; the foot.
private struct GeneralSettings: View {
    let user: AppUser
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(TaskStore.self) private var store
    @Environment(Connections.self) private var connections
    @Environment(\.colorScheme) private var scheme
    @Environment(\.settingsMargin) private var margin
    @State private var legal: URL?
    private let offer = AIOffer.shared
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        @Bindable var prefs = prefs
        ScrollView {
            VStack(spacing: 0) {
                SettingsGroup(label: "General", first: true) {
                    SettingsRow(title: "Appearance") {
                        // Until one is picked, the device's setting is the one shown.
                        SegmentedSwitch(label: "Appearance", options: [(Preferences.Appearance.light, "Light"), (.dark, "Dark")],
                                        selection: Binding(get: { prefs.appearance ?? (scheme == .dark ? .dark : .light) }, set: { prefs.appearance = $0 }),
                                        width: 168, quiet: true)
                            .accessibilityIdentifier("settings.appearance")
                    }
                    SettingsRow(title: "Accent", sep: true) {
                        // The last swatch's ring ends on the margin.
                        AccentSwatches(selection: $prefs.accent)
                            .padding(.trailing, -8)
                            .accessibilityIdentifier("settings.accent")
                    }
                    if offer.voice == true {
                        SettingsRow(title: "Spoken language", sep: true) {
                            SettingsPick(label: "Spoken language",
                                         options: [(String?.none, offer.transcribe == true ? "Automatic" : "Automatic (\(SpokenLanguages.name(guess)))")]
                                            + SpokenLanguages.all().map { (Optional($0.tag), $0.name) },
                                         selection: $prefs.voiceLanguage,
                                         value: prefs.voiceLanguage.map(SpokenLanguages.name) ?? "Automatic",
                                         dividerAfterFirst: true)
                                .accessibilityIdentifier("settings.language")
                        }
                    }
                    SettingsRow(title: "Week starts on", sep: true) {
                        SegmentedSwitch(label: "Week starts on", options: [(1, "Monday"), (0, "Sunday")], selection: $prefs.weekStart,
                                        width: 168, quiet: true)
                            .accessibilityIdentifier("settings.weekStart")
                    }
                    SettingsRow(title: "Task order", sep: true) {
                        SettingsPick(label: "Task order", options: TaskSort.options.map { ($0, $0.label) }, selection: $prefs.sort)
                            .accessibilityIdentifier("settings.order")
                    }
                    SettingsSwitchRow(title: "Sounds", isOn: sounds, sep: true, id: "settings.sounds")
                    SettingsSwitchRow(title: "App icon badge", isOn: badge, sep: true, id: "settings.badge")
                }

                SettingsGroup(label: "Claude") {
                    NavigationLink(value: Router.SettingsPage.claude) {
                        HStack(spacing: 16) {
                            Text("Hyperanchor in Claude")
                                .font(.token(Tokens.Typography.body, weight: .medium))
                                .foregroundStyle(.ink)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                            if connections.connected {
                                Text("Connected")
                                    .font(.token(Tokens.Typography.body))
                                    .foregroundStyle(.ink3)
                                    .lineLimit(1)
                                    .transition(.opacity)
                            }
                            SettingsChevron()
                        }
                        .animation(.easeOut(duration: Tokens.Motion.base), value: connections.connected)
                    }
                    .buttonStyle(SettingsGoStyle())
                    .accessibilityIdentifier("settings.claude")
                }

                SettingsGroup(label: "Account") {
                    NavigationLink(value: Router.SettingsPage.account) { account }
                        .buttonStyle(SettingsGoStyle())
                        .accessibilityLabel("\(user.name): account")
                        .accessibilityIdentifier("settings.account")
                }

                foot
            }
            .padding(.horizontal, margin)
        }
        .settingsChrome("Settings")
        .task { await connections.load(model.session.backend) }
        .sheet(item: $legal) { SafariView(url: $0).ignoresSafeArea() }
    }

    /// Who is signed in: the email under the name on iPhone, at the end of the line on iPad.
    private var account: some View {
        HStack(spacing: 12) {
            Avatar(user: user, size: 28)
            if isPad {
                Text(user.name)
                    .font(.token(Tokens.Typography.body, weight: .medium))
                    .foregroundStyle(.ink)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 16)
                Text(user.email)
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text(user.name)
                        .font(.token(Tokens.Typography.body, weight: .medium))
                        .foregroundStyle(.ink)
                    Text(user.email)
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                        .truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            SettingsChevron()
        }
        .padding(.vertical, 6)
    }

    /// Privacy · Terms · Support, and the keyboard shortcuts on iPad: one line while it fits, then one under the other.
    /// The version under them.
    private var foot: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    links(stacked: false)
                    Spacer(minLength: 0)
                    shortcuts
                }
                VStack(alignment: .leading, spacing: 0) {
                    links(stacked: false)
                    shortcuts
                }
                VStack(alignment: .leading, spacing: 0) {
                    links(stacked: true)
                    shortcuts
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(minHeight: 68)
            Text(verbatim: "Hyperanchor \(Self.version)")
                .font(.token(Tokens.Typography.caption))
                .foregroundStyle(.ink3)
                .padding(.bottom, 16)
                .accessibilityIdentifier("settings.version")
        }
        .padding(.top, 12)
    }

    private func links(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            link("Privacy", AppConfig.privacyURL)
            link("Terms", AppConfig.termsURL)
            link("Support", AppConfig.supportURL)
        }
        .fixedSize(horizontal: !stacked, vertical: false)
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Button(title) { legal = url }
            .font(.token(Tokens.Typography.footnote))
            .foregroundStyle(.ink3)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("settings.\(title.lowercased())")
    }

    /// iPad: the keyboard shortcuts (`?` opens them too). Touch screens have no keys to learn.
    @ViewBuilder
    private var shortcuts: some View {
        if isPad {
            NavigationLink(value: Router.SettingsPage.shortcuts) {
                HStack(spacing: 8) {
                    Text("Keyboard shortcuts")
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                        .fixedSize()
                    Kbd(text: "?")
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel("Keyboard shortcuts")
            .accessibilityIdentifier("settings.shortcuts")
        }
    }

    /// Turning them on plays the chime, so you hear what it is like.
    private var sounds: Binding<Bool> {
        Binding(get: { prefs.sounds }, set: { on in
            prefs.sounds = on
            if on { Chime.shared.play() }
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
