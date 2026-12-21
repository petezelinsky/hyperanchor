import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Settings (SettingsSheet.tsx): one quiet sheet of plain rows under small names, every change applied at once — a sheet
/// on iPhone, a window on iPad. General (appearance, the language speech is heard in where the device listens itself,
/// the first day of the week, sounds, the app icon's badge), Claude (Hyperanchor in Claude, one level down; the AI
/// features, which ask first when turned on (AIConsent), then the size guesses and the obstacles on the Roadmap) and the
/// account, one level down too: the name, exporting the tasks, signing out and, last, deleting it. Privacy · Terms ·
/// Support and the app's version at the foot (and the keyboard shortcuts on iPad). Opened on the keyboard shortcuts
/// (`?`), that list is the first page.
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
        .sheetSurface(.elevated)
        .tint(.ink)
    }

    @ViewBuilder
    private func page(_ page: Router.SettingsPage) -> some View {
        switch page {
        case .settings: GeneralSettings(user: user)
        case .account: AccountSettings(user: user)
        case .usage: UsagePage()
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
    @Environment(Router.self) private var router
    @Environment(Connections.self) private var connections
    @Environment(\.colorScheme) private var scheme
    @Environment(\.settingsMargin) private var margin
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The two choices' width (Appearance, Week starts on): one for both, so they stand in one column, growing with the
    /// text.
    @ScaledMetric(relativeTo: .footnote) private var choiceWidth: CGFloat = 168
    @State private var legal: URL?
    /// The AI question, asked when the AI features are turned on.
    @State private var askingAI = false
    private let offer = AIOffer.shared
    private let consent = AIConsent.shared
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        @Bindable var prefs = prefs
        let ai = offer.voice == true
        ScrollView {
            VStack(spacing: 0) {
                SettingsBand(title: "General", first: true)
                SettingsRow(title: "Appearance") {
                    // Until one is picked, the device's setting is the one shown.
                    SegmentedSwitch(label: "Appearance", options: [(Preferences.Appearance.light, "Light"), (.dark, "Dark")],
                                    selection: Binding(get: { prefs.appearance ?? (scheme == .dark ? .dark : .light) }, set: { prefs.appearance = $0 }),
                                    compact: true, width: choiceWidth)
                        .accessibilityIdentifier("settings.appearance")
                }
                // Heard on the server, the language needs no setting: the model hears it, and a mix of them.
                if ai, offer.transcribe != true {
                    SettingsRow(title: "Spoken language") {
                        SettingsPick(label: "Spoken language",
                                     options: [(String?.none, "Automatic (\(SpokenLanguages.name(guess)))")]
                                        + SpokenLanguages.all().map { (Optional($0.tag), $0.name) },
                                     selection: $prefs.voiceLanguage,
                                     value: prefs.voiceLanguage.map(SpokenLanguages.name) ?? "Automatic",
                                     dividerAfterFirst: true)
                            .accessibilityIdentifier("settings.language")
                    }
                }
                SettingsRow(title: "Week starts on") {
                    SegmentedSwitch(label: "Week starts on", options: [(1, "Monday"), (0, "Sunday")], selection: $prefs.weekStart,
                                    compact: true, width: choiceWidth)
                        .accessibilityIdentifier("settings.weekStart")
                }
                SettingsSwitchRow(title: "Sounds", isOn: sounds, id: "settings.sounds")
                SettingsSwitchRow(title: "App icon badge", isOn: badge, id: "settings.badge", last: true)

                SettingsBand(title: "Claude")
                // What the AI has used today, where the server offers it (moved here from the side panel).
                if ai {
                    NavigationLink(value: Router.SettingsPage.usage) {
                        SettingsGoRow(title: "Usage", trail: offer.usage.map { "\(UsageSummary.count($0.today.left)) left today" })
                    }
                    .buttonStyle(SettingsGoStyle())
                    .accessibilityIdentifier("settings.usage")
                }
                NavigationLink(value: Router.SettingsPage.claude) {
                    SettingsGoRow(title: "Hyperanchor in Claude", trail: connections.connected ? "Connected" : nil)
                }
                .buttonStyle(SettingsGoStyle(last: !ai))
                .accessibilityIdentifier("settings.claude")
                // Only where the server offers the AI (it has the key); turning it on asks first, and the guesses and the
                // obstacles are listed only once it is allowed.
                if ai {
                    SettingsSwitchRow(title: "AI features", isOn: aiFeatures, id: "settings.ai", last: !consent.granted)
                }
                if ai, consent.granted {
                    SettingsSwitchRow(title: "Guess task sizes", isOn: $prefs.sizeGuesses, id: "settings.sizeGuesses",
                                      last: !Features.roadmap)
                    if Features.roadmap {
                        SettingsSwitchRow(title: "Mark obstacles on the Roadmap", isOn: $prefs.obstacles, id: "settings.obstacles", last: true)
                    }
                }

                SettingsBand(title: "Account")
                NavigationLink(value: Router.SettingsPage.account) {
                    // iPhone: the email under the name; iPad: at the end of the line.
                    SettingsGoRow(title: user.name, hint: isPad ? nil : user.email, trail: isPad ? user.email : nil) {
                        Avatar(user: user, size: 28)
                    }
                }
                .buttonStyle(SettingsGoStyle(last: true))
                .accessibilityLabel("\(user.name): account")
                .accessibilityIdentifier("settings.account")

                if pinsFoot {
                    version
                        .padding(.horizontal, margin)
                        .padding(.top, 20)
                        .padding(.bottom, 12)
                } else {
                    foot
                }
            }
            .animation(.easeOut(duration: Tokens.Motion.base), value: consent.granted)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsFoot {
                linkRow
                    .padding(.horizontal, margin)
                    .padding(.vertical, 12)
                    .background(.elevated)
            }
        }
        .settingsChrome("Settings")
        .aiQuestion(isPresented: $askingAI)
        .task { await connections.load(model.session.backend) }
        .task { await offer.refresh(model.session.backend) }
        .sheet(item: $legal) { SafariView(url: $0).ignoresSafeArea() }
    }

    /// iPad's window has a height of its own, which the page all but fills: there the links stay at its foot, as a
    /// window's bar does, and the version ends the page. A phone's sheet is as tall as the screen: there the links and
    /// the version follow the last group, as on the web, so no empty stretch opens between the page and its foot. At
    /// accessibility sizes they end the page everywhere.
    private var pinsFoot: Bool { isPad && !typeSize.isAccessibilitySize }

    /// The links, then the version, right after the last group.
    private var foot: some View {
        VStack(alignment: .leading, spacing: 0) {
            linkRow
            version
        }
        .padding(.horizontal, margin)
        .padding(.top, 16)
        .padding(.bottom, 24)
    }

    /// Privacy · Terms · Support, and on iPad the keyboard shortcuts (a touch screen has no keys to learn): one row while
    /// it fits, the links under each other where it doesn't. Each link answers in a 44-point square at least.
    private var linkRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                links(stacked: false)
                Spacer(minLength: 0)
                if isPad { shortcuts }
            }
            VStack(alignment: .leading, spacing: 2) {
                links(stacked: true)
                if isPad { shortcuts }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var version: some View {
        Text(verbatim: "Hyperanchor \(Self.version)")
            .font(.token(Tokens.Typography.caption))
            .foregroundStyle(.ink3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("settings.version")
    }

    private func links(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            link("Privacy", AppConfig.privacyURL, stacked: stacked)
            link("Terms", AppConfig.termsURL, stacked: stacked)
            link("Support", AppConfig.supportURL, stacked: stacked)
        }
        .fixedSize(horizontal: !stacked, vertical: false)
    }

    private func link(_ title: String, _ url: URL, stacked: Bool) -> some View {
        Button { legal = url } label: {
            Text(title)
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
                .lineLimit(1)
                // In a row a short word sits in the middle of its square; under each other they line up on the left.
                .frame(minWidth: 44, minHeight: 44, alignment: stacked ? .leading : .center)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("settings.\(title.lowercased())")
    }

    /// The keyboard shortcuts, one level down, with the key that opens them anywhere.
    private var shortcuts: some View {
        NavigationLink(value: Router.SettingsPage.shortcuts) {
            HStack(spacing: 8) {
                Text("Keyboard shortcuts")
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(.ink3)
                Kbd(text: "?")
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle(radius: Tokens.Radius.sm))
        .padding(.trailing, -12)
        .accessibilityIdentifier("settings.shortcuts")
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

    /// Turning sounds on lets you hear what it is like.
    private var sounds: Binding<Bool> {
        Binding(get: { prefs.sounds }, set: { on in
            prefs.sounds = on
            if on { Chime.shared.play() }
        })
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
                    CloseToolbarButton {
                        router.showSettings = false
                    }
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("settings.close")
                }
            }
    }
}
