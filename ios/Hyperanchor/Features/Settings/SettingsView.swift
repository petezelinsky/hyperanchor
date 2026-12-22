import SwiftUI
import UIKit
import UserNotifications

/// Settings (SettingsSheet.tsx): groups of rows on cards, every change applied at once — a sheet on iPhone, a window on
/// iPad. First who is signed in (the way to the account, one level down) and Sign out; General (appearance, the language
/// speech is heard in where the device listens itself, the first day of the week, sounds, the app icon's badge, on iPad
/// the keyboard shortcuts); Claude (Usage and Hyperanchor in Claude, one level down; the AI features, which ask first
/// when turned on (AIConsent), then the size guesses and the obstacles on the Roadmap). Privacy, Terms, Support and the
/// app's version are the last thing of all. Opened on the keyboard shortcuts (`?`), that list is the first page.
struct SettingsView: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @State private var connections = Connections()
    @State private var work = SettingsWork()
    @State private var wide = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        NavigationStack {
            page(router.settingsPage)
                .navigationDestination(for: Router.SettingsPage.self) { page($0) }
        }
        // (The window's own width: inside a sheet the size class says "compact" on iPad too.)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 500 } action: { wide = $0 }
        .environment(connections)
        .environment(work)
        .environment(\.settingsMargin, wide ? 24 : 16)
        .interactiveDismissDisabled(work.busy != nil)
        .sheetSurface(.sheetGray)
        .modifier(SettingsWindow())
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

/// What is under way that must be seen to its end (signing out, erasing, deleting): meanwhile the sheet stays and
/// nothing else on it answers.
@MainActor
@Observable
final class SettingsWork {
    enum Job { case signOut, erase, delete }
    var busy: Job?
}

/// iPad: a window as tall as Settings' first page, up to the screen, so the account stands at its top and the links at
/// its foot without scrolling. The same for every page in it. (Before iPadOS 18, the system's form sheet.)
private struct SettingsWindow: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18, *), UIDevice.current.userInterfaceIdiom == .pad {
            content.presentationSizing(TallForm())
        } else {
            content
        }
    }

    @available(iOS 18, *)
    private struct TallForm: PresentationSizing {
        func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
            ProposedViewSize(width: 580, height: 940)
        }
    }
}

/// The first page: the account, General, Claude; the links and the version at its foot.
private struct GeneralSettings: View {
    let user: AppUser
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(TaskStore.self) private var store
    @Environment(Connections.self) private var connections
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The two choices' width under their names, growing with the text.
    @ScaledMetric(relativeTo: .footnote) private var stackedWidth: CGFloat = 168
    @State private var legal: URL?
    /// The AI question, asked when the AI features are turned on.
    @State private var askingAI = false
    private let offer = AIOffer.shared
    private let consent = AIConsent.shared
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        // The foot stands on the sheet's bottom while the rows leave room above it, and ends the scroll when they don't.
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 0) {
                    account
                    general(narrow: page.size.width < 350)
                    claude
                    Spacer(minLength: 12)
                    foot
                }
                .frame(minHeight: page.size.height, alignment: .top)
                .animation(Motion.choose(Motion.settle, reduceMotion: reduceMotion), value: [offer.voice == true, consent.granted])
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .settingsChrome("Settings")
        .aiQuestion(isPresented: $askingAI)
        .task { await connections.load(model.session) }
        .task { await offer.refresh(model.session.backend) }
        .sheet(item: $legal) { SafariView(url: $0).ignoresSafeArea() }
    }

    /// Who is signed in, and the way out right under it.
    private var account: some View {
        SettingsGroup(first: true) {
            NavigationLink(value: Router.SettingsPage.account) {
                SettingsGoRow(title: user.name, hint: user.email.breakable, weight: .semibold) {
                    Avatar(user: user, size: 44)
                }
                .padding(.vertical, 5)
            }
            .buttonStyle(SettingsGoStyle())
            .accessibilityLabel("\(user.name): account")
            .accessibilityIdentifier("settings.account")
            SignOutRow()
        }
    }

    /// The two choices (Appearance, Week starts on) are as wide as each other, so they stand in one column, and go under
    /// their names together: earlier than other controls, since beside them the names run out of room first, and always on
    /// a narrow screen (iOS's Larger Text display zoom).
    private func general(narrow: Bool) -> some View {
        @Bindable var prefs = prefs
        let stacksFrom: DynamicTypeSize = narrow ? .xSmall : .xxLarge
        let choiceWidth = typeSize >= stacksFrom ? min(stackedWidth, 256) : 168
        return SettingsGroup(title: "General") {
            SettingsRow(title: "Appearance", stacksFrom: stacksFrom) {
                // Until one is picked, the device's setting is the one shown.
                SegmentedSwitch(label: "Appearance", options: [(Preferences.Appearance.light, "Light"), (.dark, "Dark")],
                                selection: Binding(get: { prefs.appearance ?? (scheme == .dark ? .dark : .light) }, set: { prefs.appearance = $0 }),
                                compact: true, width: choiceWidth)
                    .accessibilityIdentifier("settings.appearance")
            }
            // Heard on the server, the language needs no setting: the model hears it, and a mix of them.
            if offer.voice == true, offer.transcribe != true {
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
            SettingsRow(title: "Week starts on", stacksFrom: stacksFrom) {
                SegmentedSwitch(label: "Week starts on", options: [(1, "Monday"), (0, "Sunday")], selection: $prefs.weekStart,
                                compact: true, width: choiceWidth)
                    .accessibilityIdentifier("settings.weekStart")
            }
            SettingsSwitchRow(title: "Sounds", isOn: sounds, id: "settings.sounds")
            BadgeRow(last: !isPad)
            // (a touch screen has no keys to learn)
            if isPad {
                NavigationLink(value: Router.SettingsPage.shortcuts) {
                    SettingsGoRow(title: "Keyboard shortcuts")
                }
                .buttonStyle(SettingsGoStyle(last: true))
                .accessibilityIdentifier("settings.shortcuts")
            }
        }
    }

    private var claude: some View {
        @Bindable var prefs = prefs
        let ai = offer.voice == true
        return SettingsGroup(title: "Claude") {
            // What the AI has used today, where the server offers it.
            if ai {
                NavigationLink(value: Router.SettingsPage.usage) {
                    SettingsGoRow(title: "Usage", trail: offer.usage.map { "\(UsageSummary.count($0.today.left)) left today" })
                }
                .buttonStyle(SettingsGoStyle())
                .accessibilityIdentifier("settings.usage")
            }
            NavigationLink(value: Router.SettingsPage.claude) {
                SettingsGoRow(title: "Hyperanchor in Claude", trail: connections.inClaude ? "Connected" : nil)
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
                    .transition(.opacity)
                if Features.roadmap {
                    SettingsSwitchRow(title: "Mark obstacles on the Roadmap", isOn: $prefs.obstacles, id: "settings.obstacles", last: true)
                        .transition(.opacity)
                }
            }
        }
    }

    /// Privacy, Terms, Support and the version under them: one quiet block in the middle, the last thing on the page.
    private var foot: some View {
        VStack(spacing: 0) {
            // One row while it fits, under each other where it doesn't.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { links }
                VStack(spacing: 0) { links }
            }
            Text(verbatim: "Hyperanchor \(Self.version)")
                .font(.token(Tokens.Typography.caption))
                .foregroundStyle(.ink3)
                .accessibilityIdentifier("settings.version")
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 4)
        .geometryGroup()
    }

    @ViewBuilder
    private var links: some View {
        link("Privacy", AppConfig.privacyURL)
        link("Terms", AppConfig.termsURL)
        link("Support", AppConfig.supportURL)
    }

    private func link(_ title: String, _ url: URL) -> some View {
        Button { legal = url } label: {
            Text(title)
                .font(.token(Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 6)
                .tapTarget()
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

/// The app icon's badge. On asks iOS for permission first; when iOS says no, the switch goes back and the row says what
/// holds it off, with the way there. Allowed there, it is on when the person comes back.
private struct BadgeRow: View {
    let last: Bool
    @Environment(Preferences.self) private var prefs
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    /// What the switch shows: the wish while iOS is being asked, then the answer.
    @State private var on = false
    @State private var refused = false

    var body: some View {
        VStack(spacing: 0) {
            SettingsSwitchRow(title: "App icon badge", isOn: Binding(get: { on }, set: turn), id: "settings.badge", last: last || refused)
            if refused {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Notifications are off for Hyperanchor in iOS Settings.")
                        .font(.token(Tokens.Typography.footnote))
                        .foregroundStyle(.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(OutlineButtonStyle())
                }
                .padding(.top, -7)
                .settingsRowPlace(last: last)
                .transition(.opacity)
            }
        }
        .onAppear { on = prefs.showBadge }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, refused else { return }
            Task { if await !Self.denied() { turn(true) } }
        }
    }

    private func turn(_ wanted: Bool) {
        on = wanted
        guard wanted else {
            prefs.showBadge = false
            AppBadge.set(0)
            say(refused: false)
            return
        }
        Task {
            let allowed = await AppBadge.requestPermission()
            on = allowed
            prefs.showBadge = allowed
            say(refused: allowed ? false : await Self.denied())
        }
    }

    private func say(refused now: Bool) {
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { refused = now }
    }

    private static func denied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}

/// Signing out, on Settings' first page and on the account's. What hasn't been saved yet is sent first (the row shows a
/// spinner); when that can't be done, it asks whether to leave without it.
struct SignOutRow: View {
    var last = true
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var router
    @Environment(SettingsWork.self) private var work
    @State private var asking = false

    var body: some View {
        Button(action: leave) {
            SettingsGoRow(title: "Sign out", symbol: nil, busy: work.busy == .signOut)
        }
        .buttonStyle(SettingsGoStyle(last: last))
        .accessibilityIdentifier("settings.signOut")
        .alert("Sign out anyway?", isPresented: $asking) {
            Button("Cancel", role: .cancel) {}
            Button("Sign out") {
                router.showSettings = false
                model.signOutAnyway()
            }
        } message: {
            Text("Some changes haven’t been saved yet. They stay on this device until you sign in here again.")
        }
    }

    private func leave() {
        work.busy = .signOut
        Task {
            let left = await model.signOut()
            work.busy = nil
            if left { router.showSettings = false } else { asking = true }
        }
    }
}

extension View {
    /// A Settings page: its name in the bar, a way to close, the sheet's gray. While something is being seen to its end,
    /// nothing on it answers.
    func settingsChrome(_ title: String) -> some View {
        modifier(SettingsChrome(title: title))
    }
}

private struct SettingsChrome: ViewModifier {
    let title: String
    @Environment(Router.self) private var router
    @Environment(SettingsWork.self) private var work

    func body(content: Content) -> some View {
        let busy = work.busy != nil
        content
            .disabled(busy)
            .background(.sheetGray)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(busy)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    CloseToolbarButton {
                        router.showSettings = false
                    }
                    .keyboardShortcut(.cancelAction)
                    .disabled(busy)
                    .accessibilityIdentifier("settings.close")
                }
            }
    }
}
