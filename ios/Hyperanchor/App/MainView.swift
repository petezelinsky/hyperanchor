import SwiftUI
import WidgetKit

/// Edge to edge, as on the web: on iPad the sidebar on the left (it can be hidden) and the work area beside it with one
/// bar on top; on iPhone one row on top (`PageBar`), the page under it, and the pages in a row at the screen's foot
/// (`PageTabs`). Focus, Settings and the month to pick a day from open over it; Speak lies over it, and what was said
/// comes into the page out of its sky.
struct MainView: View {
    let user: AppUser
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @Environment(Toaster.self) private var toaster
    @Environment(AppModel.self) private var model
    @Environment(Planner.self) private var agent
    @Environment(SpeakModel.self) private var speak
    @Environment(\.palette) private var palette
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sync = SyncState()
    /// iPhone: whether something of the page is under the row on top.
    @State private var scroll = PageScroll()
    /// iPhone: Goals and the Roadmap, side by side.
    @State private var turn = GoalsTurn()
    /// The home indicator's room at the window's foot.
    @State private var foot: CGFloat = 34
    @State private var windowWidth: CGFloat = 402
    @Namespace private var zoom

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
                // iPhone: the row sits on the page, which scrolls on under it.
                PageContent(user: user, wide: wide)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(scroll)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if !wide { TopRow(scroll: scroll) }
                    }
                    .tracksPageScroll(scroll, enabled: !wide)
                    .fadesIntoPageTabs()
            }
            // iPhone's Day keeps New task and Speak in a bar at the bottom: toasts float above it.
            .toastHost(bottom: wide ? 24 : 20, lift: !wide && router.tab == .day ? 64 : 0, covered: router.roadmapSheet)
            // iPad, on Analytics: the AI summary in a sidebar on the right of the work area.
            .summaryDock(active: wide && router.tab == .analytics && AIOffer.shared.summary != false)
            .standsOverPageTabs(!wide, foot: foot)
        }
        .background(.surface)
        // Narrower than 1024 points, the sidebar keeps its own answer (and starts hidden).
        .onGeometryChange(for: Bool.self) { $0.size.width < 1024 } action: { prefs.narrowSidebarWindow = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        .environment(\.windowWidth, windowWidth)
        .environment(turn)
        .tint(palette.accent)
        .environment(sync)
        .sheet(isPresented: $router.showSettings) {
            SettingsView(user: user)
                .modifier(GoalZoomIn(id: router.settingsPage.zoom, namespace: router.settingsCard ?? zoom, on: router.settingsCard != nil))
        }
        .sheet(isPresented: Binding(get: { !wide && router.showDayPicker }, set: { router.showDayPicker = $0 })) {
            DayPickerSheet()
        }
        .sheet(isPresented: $router.showSearch) { SearchSheet() }
        .taskGoalSheet()
        .fullScreenCover(isPresented: $router.focus) {
            FocusView().aiQuestion($router.askAI, agent: { $0 == .agent }, feature: \.feature, allowed: answered).speaksOver(inFocus: true)
        }
        // The AI question (AIConsent): once, when the server offers the AI and this account hasn't answered on this
        // device — nothing goes to the AI before that; and before Speak while the AI is off, which opens once allowed.
        // (On the first visit the greeting comes first, and the question with the first thing that needs the AI.)
        // (Over Focus, Focus shows it.)
        .aiQuestion(Binding(get: { router.focus ? nil : router.askAI }, set: { router.askAI = $0 }), agent: { $0 == .agent }, feature: \.feature, allowed: answered)
        .onChange(of: firstQuestionDue, initial: true) { _, due in
            if due { router.askAI = .first }
        }
        // What comes up in front at a touch is felt as it starts to move (Haptics.open).
        .feelsOpening(router.showSettings)
        .feelsOpening(router.focus)
        .feelsOpening(router.showSpeak)
        .feelsOpening(router.showDayPicker)
        .feelsOpening(router.showSearch)
        .feelsOpening(router.goalOpen)
        .modifier(ShakeToUndo())
        // The keyboard shortcut list now lives in Settings.
        .onChange(of: router.showShortcuts) { _, show in
            guard show else { return }
            router.showShortcuts = false
            router.openSettings(.shortcuts)
        }
        // A new page starts with its bar in place.
        .onChange(of: router.tab) { _, tab in scroll.began(tab, at: tab == .goals && !wide ? turn.down : 0) }
        // A window that changes width (iPad: Split View, Slide Over) keeps nothing open that its new layout has no
        // way to show, or to close: the account's panel is the wide one's.
        .onChange(of: wide, initial: true) { _, wide in
            router.wide = wide
            if !wide { router.showAccount = false }
        }
        // iPhone's Profile opens with its week on it, and the Roadmap, a word away from the goals, with its road: the
        // two years it is drawn from come once the app stands.
        .task(id: clock.today) {
            guard !wide else { return }
            await store.load(AnalyticsPeriod(account: model.analytics.account, period: .week, offset: 0, today: clock.today, weekStart: prefs.weekStart).range)
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled { await store.learn(clock.today.adding(days: -365)...clock.today.adding(days: 365)) }
            // (What the agent has noticed is there as its page is opened.)
            if !Task.isCancelled { agent.notice() }
        }
        // Of what is done on many days, a day that was missed goes to the end, once the days ahead are known.
        .task(id: clock.today) {
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            await store.learn(clock.today.adding(days: -60)...clock.today.adding(days: 365))
            if !Task.isCancelled { model.settleRuns(today: clock.today) }
        }
        // An open Today follows midnight (and a change of time zone).
        .onChange(of: clock.today) { old, new in router.follow(new, from: old) }
        // What follows the tasks outside this window (saving's status, the widget, the icon's badge) reads them on its
        // own: a task ticked redraws its row, not everything here.
        .background { Upkeep(sync: sync) }
        .task { await AIOffer.shared.refresh(model.session.backend) }
        .task { await NightStage.prepare() }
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
        // iPad: where the server has no AI, the sidebar has no Agent.
        .onChange(of: AIOffer.shared.voice, initial: true) { _, voice in
            if voice == false, wide, router.tab == .agent { router.open(.tasks) }
        }
        .onDisappear { AIOffer.shared.reset() }
        // `-speak` (screenshots): Speak opens once the page is up.
        .task {
            guard model.launch.speak else { return }
            try? await Task.sleep(for: .milliseconds(800))
            speak.open()
        }
        .outOfReach(router.moment != nil)
        .speaksOver(bar: wide ? 0 : 64 + PageTabs.room(foot))
        .readsFoot($foot)
    }

    /// The AI is allowed: Speak opens, or the plan is made, if it was asked about for that.
    private func answered(_ asked: Router.AIQuestion) {
        switch asked {
        case .first: break
        case .speak: speak.open()
        case .agent: agent.goOn()
        }
    }

    /// The first AI question is due: the server offers the AI, this account hasn't answered on this device, and nothing
    /// else is open over the page (it waits for that to close). Someone who has only just come isn't met with it: they are
    /// asked as they first speak or have something planned, or as the app opens the next time.
    private var firstQuestionDue: Bool {
        AIOffer.shared.voice == true && AIConsent.shared.unanswered && router.askAI == nil
            && prefs.welcomed && !FirstSteps.shared.justCame
            && !router.showSettings && !router.showSpeak && !router.focus
            && !router.showDayPicker && !router.showAccount
    }
}

/// What the app keeps in step with the tasks where nothing is drawn: whether saving takes a moment (the bar says so), the
/// Today widget and the icon's badge.
private struct Upkeep: View {
    let sync: SyncState
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @Environment(AppModel.self) private var model

    var body: some View {
        let waiting = store.pendingCount + goals.pendingCount > 0
        let today = store.tasks(on: clock.today)
        let badge = prefs.showBadge ? today.count { !$0.done } : 0
        let snapshot = model.snapshot()
        Color.clear
            .accessibilityHidden(true)
            // Saving shows only when it takes a moment: quick saves don't flash "Saving…".
            .task(id: waiting) {
                guard waiting else { return sync.slow = false }
                try? await Task.sleep(for: .milliseconds(700))
                if !Task.isCancelled { sync.slow = true }
            }
            .task(id: snapshot) {
                // Several changes in a row are one change to the widget.
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                await Task.detached(priority: .utility) { snapshot.save() }.value
                WidgetCenter.shared.reloadAllTimelines()
            }
            .task(id: badge) { AppBadge.set(badge) }
            // The buttons under the notes, and the notes themselves, are in the language on screen.
            .onChange(of: Language.shared.current) { _, _ in
                model.reminders.name()
                model.reminders.soon()
            }
    }
}

/// Shaking the iPhone takes back the last action, after asking (as iOS does everywhere): on the page, and in an open goal
/// and Focus, which cover the page and have their own.
struct ShakeToUndo: ViewModifier {
    /// In an open goal and in Focus: whether nothing is open over it. Nil: on the page.
    var free: Bool?
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(AppModel.self) private var model
    @State private var asking = false

    func body(content: Content) -> some View {
        content
            .alert(tr("Undo the last action?"), isPresented: $asking) {
                Button(tr("Cancel|undo"), role: .cancel) {}
                Button(tr("Undo")) { model.keyboard.undo() }
            }
            .onReceive(NotificationCenter.default.publisher(for: .deviceDidShake)) { _ in
                guard store.undoCount > 0, answers else { return }
                asking = true
            }
    }

    private var answers: Bool { !router.showSpeak && (free ?? (router.askAI == nil && !router.covered)) }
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
    /// `covered`: a sheet that leaves the page in reach lies over them, and shows them itself.
    func toastHost(bottom: CGFloat = 20, lift: CGFloat = 0, covered: Bool = false) -> some View {
        overlayPreferenceValue(ToastInsetKey.self) { inset in
            ToastOverlay(bottom: bottom + (inset ?? lift), covered: covered)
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

/// The page on screen: Tasks' day, week or month; Goals; the Roadmap; the Agent; and Analytics, which on iPhone is a card on
/// the person's own page.
struct PageContent: View {
    let user: AppUser
    let wide: Bool
    @Environment(Router.self) private var router

    var body: some View {
        switch router.tab {
        case .day: DayScreen(user: user)
        case .week: WeekScreen(user: user)
        case .month: MonthScreen(user: user)
        case .goals, .roadmap:
            if !wide { GoalsPager(user: user) } else if router.tab == .goals { GoalsScreen(user: user) } else { RoadmapScreen(user: user) }
        case .analytics: if wide { AnalyticsScreen() } else { ProfileScreen(user: user) }
        case .agent: AgentPage(user: user)
        }
    }
}
