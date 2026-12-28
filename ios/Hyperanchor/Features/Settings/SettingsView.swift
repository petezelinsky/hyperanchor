import SwiftUI
import UIKit

/// Settings (SettingsSheet.tsx): groups of rows on cards, every change applied at once — a sheet on iPhone, a window on
/// iPad. First who is signed in (the way to the account, one level down) and Sign out; General (appearance, the app's
/// language and the one speech is heard in where the device listens itself, the first day of the week, what the phone says by
/// itself and the person's calendars one level down, on iPad the keyboard shortcuts); AI (Usage and Hyperanchor in AI chats, one level down; the AI
/// features, which ask first when turned on (AIConsent), then the size guesses and the obstacles on the Roadmap).
/// Privacy, Terms, Support and the app's version are the last thing of all. Opened on the keyboard shortcuts (`?`), that
/// list is the first page.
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
        .sheetSurface(SettingsMetrics.page)
        .modifier(SettingsWindow())
        .tint(.ink)
    }

    @ViewBuilder
    private func page(_ page: Router.SettingsPage) -> some View {
        switch page {
        case .settings: GeneralSettings(user: user)
        case .account: AccountSettings(user: user)
        case .usage:
            TokensPage().settingsChrome(tr("Tokens"))
        case .shortcuts: ShortcutsView()
        case .notifications: NotificationsSettings()
        case .calendar: CalendarSettings()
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var legal: URL?
    /// The AI question, asked when the AI features are turned on.
    @State private var askingAI = false
    @State private var askingObstacles = false
    private let offer = AIOffer.shared
    private let consent = AIConsent.shared
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        // The foot stands on the sheet's bottom while the rows leave room above it, and ends the scroll when they don't.
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 0) {
                    account
                    general
                    claude
                    Spacer(minLength: 12)
                    foot
                }
                .frame(minHeight: page.size.height, alignment: .top)
                .animation(Motion.choose(Motion.settle, reduceMotion: reduceMotion), value: [offer.voice == true, consent.granted])
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .settingsChrome(tr("Settings"))
        .aiQuestion(isPresented: $askingAI)
        .obstaclesQuestion(isPresented: $askingObstacles)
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
            .accessibilityLabel(tr("{name}: account", ["name": user.name]))
            .accessibilityIdentifier("settings.account")
            SignOutRow()
        }
    }

    /// What is one of several is the system's pop-up button in every row: what it is now, in words, and a tap away the list.
    private var general: some View {
        @Bindable var prefs = prefs
        return SettingsGroup(title: tr("General")) {
            SettingsRow(title: tr("Appearance")) {
                // (The device's own is what it goes by until another is picked, and it can be gone back to.)
                SettingsPick(label: tr("Appearance"), options: [(Preferences.Appearance?.none, tr("System|appearance")), (.light, tr("Light")), (.dark, tr("Dark"))],
                             selection: $prefs.appearance)
                    .accessibilityIdentifier("settings.appearance")
            }
            // The app's own; each by its own name, whichever is on screen.
            SettingsRow(title: tr("Language")) {
                SettingsPick(label: tr("Language"),
                             options: Lang.allCases.map { ($0, $0.name) },
                             selection: Binding(get: { Language.shared.current }, set: { Language.shared.choose($0) }))
                    .accessibilityIdentifier("settings.language")
            }
            // Heard on the server, the language needs no setting: the model hears it, and a mix of them.
            if offer.voice == true, offer.transcribe != true {
                SettingsRow(title: tr("Spoken language")) {
                    SettingsPick(label: tr("Spoken language"),
                                 options: [(String?.none, tr("Automatic ({language})", ["language": SpokenLanguages.name(guess)]))]
                                    + SpokenLanguages.all().map { (Optional($0.tag), $0.name) },
                                 selection: $prefs.voiceLanguage,
                                 value: prefs.voiceLanguage.map(SpokenLanguages.name) ?? tr("Automatic"),
                                 dividerAfterFirst: true)
                        .accessibilityIdentifier("settings.spokenLanguage")
                }
            }
            SettingsRow(title: tr("First day of the week")) {
                SettingsPick(label: tr("First day of the week"), options: [(1, tr("Monday")), (0, tr("Sunday"))], selection: $prefs.weekStart)
                    .accessibilityIdentifier("settings.weekStart")
            }
            NavigationLink(value: Router.SettingsPage.notifications) {
                SettingsGoRow(title: tr("Notifications"))
            }
            .buttonStyle(SettingsGoStyle())
            .accessibilityIdentifier("settings.notifications")
            NavigationLink(value: Router.SettingsPage.calendar) {
                SettingsGoRow(title: tr("Calendar"), trail: prefs.calendar && model.calendar.permission == .allowed ? tr("On") : tr("Off"))
            }
            .buttonStyle(SettingsGoStyle(last: !isPad))
            .accessibilityIdentifier("settings.calendar")
            // (a touch screen has no keys to learn)
            if isPad {
                NavigationLink(value: Router.SettingsPage.shortcuts) {
                    SettingsGoRow(title: tr("Keyboard shortcuts"))
                }
                .buttonStyle(SettingsGoStyle(last: true))
                .accessibilityIdentifier("settings.shortcuts")
            }
        }
    }

    private var claude: some View {
        @Bindable var prefs = prefs
        let ai = offer.voice == true
        return SettingsGroup(title: "AI") {
            // What the AI has used today, where the server offers it.
            if ai {
                NavigationLink(value: Router.SettingsPage.usage) {
                    SettingsGoRow(title: tr("Tokens"), trail: offer.usage.map { tr("{n} left today", ["n": num($0.today.left)]) })
                }
                .buttonStyle(SettingsGoStyle())
                .accessibilityIdentifier("settings.usage")
            }
            NavigationLink(value: Router.SettingsPage.claude) {
                SettingsGoRow(title: tr("Hyperanchor in AI chats"), trail: connections.connected ? tr("Connected") : nil)
            }
            .buttonStyle(SettingsGoStyle(last: !ai))
            .accessibilityIdentifier("settings.claude")
            // Only where the server offers the AI (it has the key); turning it on asks first, and the guesses and the
            // obstacles are listed only once it is allowed.
            if ai {
                SettingsSwitchRow(title: tr("AI features"), isOn: aiFeatures, id: "settings.ai", last: !consent.granted)
            }
            if ai, consent.granted {
                SettingsSwitchRow(title: tr("Guess task sizes"), isOn: $prefs.sizeGuesses, id: "settings.sizeGuesses")
                    .transition(.opacity)
                SettingsSwitchRow(title: tr("Mark obstacles on the Roadmap"), isOn: obstacles, id: "settings.obstacles", last: true)
                    .transition(.opacity)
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
        link(mark("Privacy"), AppConfig.privacyURL)
        link(mark("Terms"), AppConfig.termsURL)
        link(mark("Support"), AppConfig.supportURL)
    }

    /// (`title` in English: the identifier is made of it.)
    private func link(_ title: String, _ url: URL) -> some View {
        Button { legal = url } label: {
            Text(tr(title))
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

    /// The AI allowed before its question spoke of them, On asks about them first.
    private var obstacles: Binding<Bool> {
        Binding(get: { prefs.obstacles && consent.knowsObstacles }, set: { on in
            if on, !consent.knowsObstacles { askingObstacles = true } else { prefs.obstacles = on }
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
            SettingsGoRow(title: tr("Sign out"), symbol: nil, busy: work.busy == .signOut)
        }
        .buttonStyle(SettingsGoStyle(last: last))
        .accessibilityIdentifier("settings.signOut")
        .alert(tr("Sign out anyway?"), isPresented: $asking) {
            Button(tr("Cancel"), role: .cancel) {}
            Button(tr("Sign out")) {
                router.showSettings = false
                model.signOutAnyway()
            }
        } message: {
            Text(tr("Some changes haven’t been saved yet. They stay on this device until you sign in here again."))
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
            .background(SettingsMetrics.page)
            // (What scrolls goes under the page's own color, not a gray band.)
            .toolbarBackground(SettingsMetrics.page, for: .navigationBar)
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
