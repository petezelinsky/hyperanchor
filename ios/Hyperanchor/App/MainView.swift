import SwiftUI
import WidgetKit

/// Edge to edge, as on the web: on iPad the sidebar on the left (it can be hidden) and the work area beside it with one
/// bar on top; on iPhone the bar's two rows on top — the first stays put, the second scrolls away with the page — and the
/// page under them. Focus, Speak, Settings and the month to pick a day from open over it.
struct MainView: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @Environment(Toaster.self) private var toaster
    @Environment(AppModel.self) private var model
    @Environment(AgentModel.self) private var agent
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var sync = SyncState()
    /// iPhone: how far the page has scrolled; the bar's second row goes up with it.
    @State private var scrolled: CGFloat = 0
    @State private var dateBarHeight: CGFloat = 50
    @State private var askUndo = false

    var body: some View {
        @Bindable var router = router
        let wide = sizeClass == .regular
        HStack(spacing: 0) {
            if wide && !prefs.sidebarHidden {
                Sidebar(user: user)
                    .transition(reduceMotion ? .opacity : .move(edge: .leading))
            }
            VStack(spacing: 0) {
                if wide {
                    AppBar()
                }
                // iPhone: both rows sit on the page, so it scrolls on under them. The second slides up under the first;
                // where the first turns to glass (iOS 26), the second fades as it goes, so only the page shows through.
                // The second row lies over the top of the page, which leaves it room as a margin of what scrolls
                // (`pageTopMargin`): were that room a safe-area inset, the rows that scroll into it would stop
                // answering taps (iOS 26 and 27 keep what is under a top inset out of reach).
                // Goals has no second row (its name and New goal are in the first).
                let dateBar = !wide && router.tab != .goals
                let slide = min(max(scrolled, 0), dateBarHeight)
                let glass = PhoneTopBar.usesGlass(reduceTransparency: reduceTransparency)
                PageContent(user: user)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.pageTopInset, dateBar ? dateBarHeight : 0)
                    .overlay(alignment: .top) {
                        if dateBar {
                            PhoneDateBar()
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dateBarHeight = $0 }
                                .offset(y: -slide)
                                .opacity(glass ? 1 - slide / max(dateBarHeight, 1) : 1)
                                // Tucked away under the first row, it is out of the finger's way too.
                                .allowsHitTesting(slide < dateBarHeight - 1)
                        }
                    }
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if !wide {
                            PhoneTopBar(scrolled: scrolled > 4)
                        }
                    }
                    .modifier(ScrollTracker(offset: $scrolled, enabled: !wide))
            }
            // iPhone's Day keeps New task and Speak in a bar at the bottom: toasts float above it.
            .toastHost(bottom: wide ? 24 : 20, lift: !wide && router.tab == .day ? 64 : 0)
            // iPad, on Analytics: the AI summary's sidebar on the right of the work area (and the lens over both).
            .summaryDock(active: wide && router.tab == .analytics && AIOffer.shared.summary != false)
        }
        .background(.surface)
        // iPhone: the page moves aside while the side panel is out.
        .movesAsideForDrawer(enabled: !wide)
        // Narrower than 1024 points, the sidebar keeps its own answer (and starts hidden).
        .onGeometryChange(for: Bool.self) { $0.size.width < 1024 } action: { prefs.narrowSidebarWindow = $0 }
        .sidePanel(user: user, enabled: !wide)
        .tint(palette.accent)
        .environment(sync)
        .sheet(isPresented: $router.showSettings) {
            SettingsView(user: user)
        }
        .sheet(isPresented: Binding(get: { !wide && router.showDayPicker }, set: { router.showDayPicker = $0 })) {
            DayPickerSheet()
        }
        .taskGoalSheet()
        .fullScreenCover(isPresented: $router.focus) {
            FocusView()
        }
        .fullScreenCover(isPresented: $router.showSpeak) {
            SpeakView()
        }
        // Speak is going: the tasks it added come into their lists as the page shows from under it.
        .onChange(of: router.showSpeak) { _, shown in
            guard !shown else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(220))
                store.land()
            }
        }
        // The AI question (AIConsent): once, when the server offers the AI and this account hasn't answered on this
        // device — nothing goes to the AI before that; and before Speak while the AI is off, which opens once allowed.
        .aiQuestion($router.askAI) { asked in
            if asked == .speak { router.showSpeak = true }
        }
        .onChange(of: firstQuestionDue, initial: true) { _, due in
            if due { router.askAI = .first }
        }
        // What comes up in front at a touch is felt as it starts to move (Haptics.open); Speak has its own, as listening
        // starts.
        .feelsOpening(router.showSettings)
        .feelsOpening(router.focus)
        .feelsOpening(router.showDayPicker)
        .feelsOpening(router.showDrawer)
        .feelsOpening(router.goalOpen)
        .feelsOpening(router.showAgentSettings)
        // Shaking the iPhone takes back the last action, after asking (as iOS does everywhere).
        .alert("Undo the last action?", isPresented: $askUndo) {
            Button("Cancel", role: .cancel) {}
            Button("Undo") { model.keyboard.undo() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
            guard store.undoCount > 0, router.askAI == nil, router.goalPick == nil, !router.showSettings, !router.showDayPicker, !router.showAccount, !router.showDrawer, !router.focus, !router.showSpeak, !router.showAgentSettings else { return }
            askUndo = true
        }
        // The keyboard shortcut list now lives in Settings.
        .onChange(of: router.showShortcuts) { _, show in
            guard show else { return }
            router.showShortcuts = false
            router.openSettings(.shortcuts)
        }
        // A new page starts with its bar in place.
        .onChange(of: router.tab) { _, _ in scrolled = 0 }
        // A window that changes width (iPad: Split View, Slide Over) keeps nothing open that its new layout has no
        // way to show, or to close: the side panel is the narrow layout's, the account's panel the wide one's.
        .onChange(of: sizeClass) { _, now in
            if now == .regular { router.closeDrawer() } else { router.showAccount = false }
        }
        // An open Today follows midnight (and a change of time zone).
        .onChange(of: clock.today) { old, new in
            if router.selected == old { router.select(new) }
        }
        // Saving shows only when it takes a moment: quick saves don't flash "Saving…".
        .task(id: store.pendingCount + goals.pendingCount > 0) {
            guard store.pendingCount + goals.pendingCount > 0 else { sync.slow = false; return }
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { sync.slow = store.pendingCount + goals.pendingCount > 0 }
        }
        .task { await AIOffer.shared.refresh(model.session.backend) }
        // Claude's size guesses start once the server says it can make them and the person has allowed the AI, and again
        // when turned back on in Settings.
        .onChange(of: prefs.sizeGuesses && AIOffer.shared.voice == true && AIConsent.shared.granted) { _, on in
            if on { model.guessSizesSoon() }
        }
        // The goals, their tasks of the last twelve weeks and this week's steps; asked again on a new day, and once the
        // AI is allowed (a goal may be due its steps).
        .task(id: clock.today) {
            await goals.load(today: clock.today, weekStart: prefs.weekStart, aiOffered: model.plansSteps)
        }
        .onChange(of: model.plansSteps) { _, plans in
            if plans { Task { await goals.load(today: clock.today, weekStart: prefs.weekStart, aiOffered: true) } }
        }
        // The agent lives with the app, not its page: where the server offers the AI, today's page comes at the start (and
        // on a new day), so the first open of the day can start the morning from any page and the sidebar shows its mark.
        .task(id: AgentStart(day: clock.today, offered: AIOffer.shared.voice == true)) {
            if Features.agent, AIOffer.shared.voice == true { await agent.load() }
        }
        // Where the Agent is off, or the server has no AI, there is no Agent page.
        .onChange(of: AIOffer.shared.voice, initial: true) { _, voice in
            if voice == false || !Features.agent, router.tab == .agent { router.open(.tasks) }
        }
        .modifier(NoRoadmap())
        .onDisappear { AIOffer.shared.reset() }
        // `-speak` (screenshots): Speak opens once the page is up.
        .task {
            guard model.launch.speak else { return }
            try? await Task.sleep(for: .milliseconds(800))
            router.showSpeak = true
        }
        .task(id: widgetSnapshot) {
            widgetSnapshot.save()
            WidgetCenter.shared.reloadAllTimelines()
        }
        .task(id: BadgeState(count: store.tasks(on: clock.today).count { !$0.done }, enabled: prefs.showBadge)) {
            AppBadge.set(prefs.showBadge ? store.tasks(on: clock.today).count { !$0.done } : 0)
        }
    }

    /// The first AI question is due: the server offers the AI, this account hasn't answered on this device, and nothing
    /// else is open over the page (it waits for that to close).
    private var firstQuestionDue: Bool {
        AIOffer.shared.voice == true && AIConsent.shared.unanswered && router.askAI == nil
            && !router.showSettings && !router.showSpeak && !router.focus
            && !router.showDayPicker && !router.showAccount && !router.showDrawer && !router.showAgentSettings
    }

    /// What the Today widget shows; rewritten (and the widget reloaded) when it changes.
    private var widgetSnapshot: WidgetSnapshot {
        let palette = AccentChoice.default.palette
        let hex = { (c: RGBA) in UInt32((c.red * 255).rounded()) << 16 | UInt32((c.green * 255).rounded()) << 8 | UInt32((c.blue * 255).rounded()) }
        return WidgetSnapshot(
            day: clock.today.description,
            tasks: store.tasks(on: clock.today).map { WidgetSnapshot.Item(title: $0.title, done: $0.done) },
            signedIn: true,
            accent: [hex(palette.accent.light), hex(palette.accent.dark)],
            track: [hex(palette.accentTrack.light), hex(palette.accentTrack.dark)]
        )
    }

    private struct AgentStart: Hashable {
        let day: DayKey
        let offered: Bool
    }

    private struct BadgeState: Hashable {
        let count: Int
        let enabled: Bool
    }
}

/// iPhone: follows how far the page on screen has scrolled (iOS 18 and later; before, the bar's second row stays).
private struct ScrollTracker: ViewModifier {
    @Binding var offset: CGFloat
    let enabled: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            // A sideways strip inside the page (wider than it is shown) doesn't move the bar.
            content.onScrollGeometryChange(for: CGFloat?.self) { g in
                g.contentSize.width > g.containerSize.width + 1 ? nil : g.contentOffset.y + g.contentInsets.top
            } action: { _, y in
                if enabled, let y { offset = y }
            }
        } else {
            content
        }
    }
}

/// iPhone: the month to pick a day from, in a glass sheet as tall as it is.
private struct DayPickerSheet: View {
    @State private var height: CGFloat = 360

    var body: some View {
        DayPicker(large: true)
            .padding(20)
            // Its own height, whatever the sheet offers, for the sheet to be that tall.
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            .fittedSheet(height: height)
    }
}

extension View {
    /// Toasts show above the bottom edge of the area this is applied to (20 pt on iPhone, 24 on iPad, as on the web),
    /// lifted above a bar the page keeps at the bottom: by what the page says with `toastInset(_:)`, else by `lift`.
    func toastHost(bottom: CGFloat = 20, lift: CGFloat = 0) -> some View {
        overlayPreferenceValue(ToastInsetKey.self) { inset in
            ToastOverlay(bottom: bottom + (inset ?? lift))
        }
    }

    /// A page with a bar of its own at the bottom (iPhone's Day: New task and Speak) gives its height here, and toasts
    /// float that much higher.
    func toastInset(_ height: CGFloat) -> some View {
        preference(key: ToastInsetKey.self, value: height)
    }
}

/// How high a page's own bottom bar is (nil: it has none).
struct ToastInsetKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil

    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        if let next = nextValue() { value = max(value ?? 0, next) }
    }
}

/// The page on screen: Tasks' day, week or month; Goals; the Roadmap; Analytics.
struct PageContent: View {
    let user: AppUser
    @Environment(Router.self) private var router

    var body: some View {
        switch router.tab {
        case .day: DayScreen(user: user)
        case .week: WeekScreen(user: user)
        case .month: MonthScreen(user: user)
        case .goals: GoalsScreen(user: user)
        case .roadmap: RoadmapScreen(user: user)
        case .analytics: AnalyticsScreen(user: user)
        case .agent: AgentScreen(user: user)
        }
    }
}

/// No Roadmap in the app for now (`Features.roadmap`): `-tab roadmap` and old links land on Tasks.
private struct NoRoadmap: ViewModifier {
    @Environment(Router.self) private var router

    func body(content: Content) -> some View {
        content.onChange(of: router.tab, initial: true) { _, tab in
            if tab == .roadmap, !Features.roadmap { router.open(.tasks) }
        }
    }
}
