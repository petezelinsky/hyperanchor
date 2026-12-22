import Foundation
import Observation

/// What the app offers for now. The Agent is on the web only. The one written here is the first (a morning, drafts), and
/// the server no longer answers it: the web's was made anew on 2026-12-21, so its page has to be written again before
/// this is switched on (see ios/README.md).
enum Features {
    static let agent = false
    /// The Roadmap stays out of the iPhone and iPad app for now (owner's decision, 2026-12-17: too heavy for a phone);
    /// the web keeps it. Off: no page, no keys, no obstacles asked of Claude, nothing about it in Settings or the AI
    /// consent.
    static let roadmap = false
}

/// Where the person is in the app, as the web's address keeps it: the screen (Day · Week · Month are Tasks; then Goals,
/// Roadmap and Analytics), the day on screen, the month and Analytics' period, and what is open over the page.
/// The keyboard shortcuts drive the same state.
@MainActor
@Observable
final class Router {
    /// The web's `View`: Tasks' three views, then the other pages (Agent last, where the server offers the AI).
    enum Tab: String, Hashable, CaseIterable {
        case day, week, month, goals, roadmap, analytics, agent

        var label: String {
            switch self {
            case .day: "Day"
            case .week: "Week"
            case .month: "Month"
            case .goals: "Goals"
            case .roadmap: "Roadmap"
            case .analytics: "Analytics"
            case .agent: "Agent"
            }
        }

        /// Day, Week or Month: the planner (Tasks).
        var isPlanner: Bool { self == .day || self == .week || self == .month }
        var page: Page {
            switch self {
            case .day, .week, .month: .tasks
            case .goals: .goals
            case .roadmap: .roadmap
            case .analytics: .analytics
            case .agent: .agent
            }
        }

        /// The planner's switch.
        static let planner: [Tab] = [.day, .week, .month]
    }

    /// The sidebar's pages (and, on iPhone, the side panel's).
    enum Page: String, Hashable, CaseIterable, Identifiable {
        case tasks, goals, roadmap, analytics, agent
        var id: String { rawValue }

        var label: String {
            switch self {
            case .tasks: "Tasks"
            case .goals: "Goals"
            case .roadmap: "Roadmap"
            case .analytics: "Analytics"
            case .agent: "Agent"
            }
        }
    }

    /// Settings' own pages.
    enum SettingsPage: Hashable { case settings, account, shortcuts, claude, usage }

    /// Why the AI question (AIConsent) is up over the page: once at the start, or before Speak while the AI is off.
    enum AIQuestion: Hashable, Identifiable {
        case first, speak
        var id: Self { self }
    }

    var tab: Tab {
        didSet {
            if tab.isPlanner { lastPlanner = tab }
            // (the page that comes on says which tasks it shows)
            if tab != oldValue { visibleTaskIDs = [] }
        }
    }
    /// The planner view Home goes back to.
    private(set) var lastPlanner: Tab = .day
    var page: Page { tab.page }

    /// The day shown by Day (and whose week Week shows).
    var selected: DayKey
    /// The first day of the month Month shows.
    var month: DayKey
    /// Analytics' kind of period, and the day whose week, month or year it shows (nil: the one running now). Another kind
    /// keeps the day: from a week of March to March, and on to its year.
    var period: Stats.Period = .week
    var periodDay: DayKey?

    /// The old in-list filter (the web has none). Kept until Day and Week drop it.
    var query = ""

    var focus = false
    var showSettings = false
    var showShortcuts = false
    /// The page Settings opens on.
    var settingsPage: SettingsPage = .settings
    /// Speak has the whole window (SpeakModel says).
    var showSpeak = false
    /// Opens it (AppModel sets this: Speak is one for each account).
    @ObservationIgnored var openSpeak: () -> Void = {}
    /// The AI question, over the page (Settings, Summarize and "Plan with AI" ask in their own sheets).
    var askAI: AIQuestion?
    /// The month to pick a day from (from the title).
    var showDayPicker = false
    var showAccount = false
    /// Usage: what the AI has used, today and over the last two weeks.
    /// The Agent's settings (from its page's bar).
    var showAgentSettings = false
    /// iPhone: the side panel (pages, the account) is out.
    var showDrawer = false
    /// iPhone: while a finger drags the side panel, how far out it is, 0…1 (nil at rest). The page moves aside with it.
    var drawerDrag: CGFloat?
    /// iPhone: how far out the side panel is on the frame being drawn, 0…1, on its way too. Nothing is redrawn for it: a
    /// finger that catches the page on its way asks for it.
    @ObservationIgnored var drawerPlace: CGFloat = 0
    /// A new task was asked for (N, Speak's way out). The page on screen takes the request and opens its field; a page
    /// just being opened finds it there.
    var composeRequest = false
    /// iPhone: what's written in the bar at the bottom and not added yet. Kept here so it stays in the field from
    /// page to page (Day, Week and Month each show the bar).
    var draft = ""

    // Keyboard: the selected row and requests the visible list carries out.
    var selectedTask: String?
    /// The open list's task ids, in screen order (for ↑ ↓); empty where the page has no list.
    var visibleTaskIDs: [String] = []
    var toggleRequest: TaskRequest?
    var editRequest: TaskRequest?
    var focusCompleteRequest: UUID?
    var focusCaptureRequest: UUID?

    /// The task whose goal is being chosen ("A step towards", from its menu).
    var goalPick: GoalPick?

    // Tasks: a big task's parts.
    /// The task whose line for a new part is open (its menu's "Split into parts" or "Add a part"); nil: none is.
    var writingPart: String?
    /// The task one of whose parts is being written (a new one, or one's words changed): the bar at the bottom steps aside
    /// for the keyboard. Set to nil, the keyboard leaves the part, and its words are kept.
    var typingPart: String?
    func stopTypingPart() { if typingPart != nil { typingPart = nil } }
    /// A task whose card has just been opened: once it has grown, all of it comes into view (`GrowingCard`).
    var openedCard: String?

    init(today: DayKey, tab: Tab = .day) {
        self.tab = tab
        if tab.isPlanner { lastPlanner = tab }
        selected = today
        month = today.startOfMonth
    }

    func reset(today: DayKey) {
        selectedTask = nil
        writingPart = nil
        selected = today
        month = today.startOfMonth
        period = .week
        periodDay = nil
        roadmapScale = .year
        focus = false
        showSpeak = false
        closeAll()
        draft = ""
    }

    /// Puts away what is open over the page, for the page itself (the widget's tap asks for today). Speak stays: words
    /// may be coming in.
    func closeAll() {
        showSettings = false
        askAI = nil
        showDayPicker = false
        showAccount = false
        showAgentSettings = false
        goalPick = nil
        showDrawer = false
        drawerDrag = nil
    }

    /// A sheet, an open goal or the voice screen is over the page.
    var sheetOpen: Bool { showSettings || showDayPicker || showSpeak || showAccount || showAgentSettings || goalOpen || goalPick != nil }

    /// Opens a page (Tasks: the planner view last on screen).
    func open(_ page: Page) {
        switch page {
        case .tasks: tab = lastPlanner
        case .goals: tab = .goals
        case .roadmap: tab = Features.roadmap ? .roadmap : lastPlanner
        case .analytics: tab = .analytics
        case .agent: tab = .agent
        }
    }

    /// A goal to bring to the front on Goals (its name was tapped on a task, on the Roadmap…).
    var goalFocus: String?
    /// A goal is open over Goals: the app's plain keys stand aside (its own are Esc and ⌘↵).
    var goalOpen = false
    /// New goal, asked for from the bar (each request is new).
    var newGoalRequest: UUID?

    /// Opens Goals with `goalId` in front.
    func openGoal(_ goalId: String) {
        goalFocus = goalId
        selectedTask = nil
        tab = .goals
    }

    /// Opens a day in the Day view.
    func open(_ day: DayKey) {
        selected = day
        month = day.startOfMonth
        focus = false
        tab = .day
    }

    /// Opens a day in the Day view with one of its tasks picked.
    func open(_ task: TaskItem) {
        open(task.date)
        selectedTask = task.id
    }

    /// Picks a day without leaving the view (the month picker, the week strip).
    func select(_ day: DayKey) {
        selected = day
        month = day.startOfMonth
        selectedTask = nil
    }

    /// Midnight, or another time zone: an open Today goes along to the new one, and so does today's month on screen
    /// (another month being looked at stays).
    func follow(_ today: DayKey, from old: DayKey) {
        guard selected == old else { return }
        let shown = month
        select(today)
        if shown != old.startOfMonth { month = shown }
    }

    func goToToday(_ today: DayKey) {
        selected = today
        month = today.startOfMonth
        periodDay = nil
        if tab == .roadmap { roadmapRequest = .today(UUID()) }
    }

    // MARK: Analytics

    /// How many periods back from now the one on screen is: 0 is now, never ahead of it.
    func periodOffset(_ today: DayKey) -> Int {
        periodDay.map { min(0, Stats.offset(of: $0, period, today: today)) } ?? 0
    }

    /// The period before or after: never past the one running now, nor back past the person's first one (`earliest`: nil
    /// while nobody knows which that is).
    private func stepPeriod(_ direction: Int, today: DayKey, earliest: DayKey?) {
        let day = Stats.shift(periodDay ?? today, by: direction, period)
        let offset = Stats.offset(of: day, period, today: today)
        if direction < 0, let earliest, Stats.bounds(period, offset: offset, today: today).end < earliest { return }
        periodDay = offset < 0 ? day : nil
    }

    /// A month of Analytics' year, gone by or running, on the page of its own (looked at from its middle).
    func openMonth(_ start: DayKey, today: DayKey) {
        period = .month
        periodDay = start == today.startOfMonth ? nil : start.adding(days: 14)
    }

    // MARK: Roadmap

    /// How much time the Roadmap shows to a screen: the bar's switch (the web's `RoadmapScale`).
    typealias RoadmapScale = RoadmapGeometry.Scale

    /// What the bar asks of the Roadmap: a step earlier or later, back to today, or a scale (the one already picked,
    /// tapped again, takes the map back to where that scale starts). Each request is new.
    enum RoadmapRequest: Equatable {
        case step(Int, UUID)
        case today(UUID)
        case zoom(RoadmapScale, UUID)
        /// Esc: the open panel closes.
        case close(UUID)
    }

    var roadmapRequest: RoadmapRequest?
    /// The scale the Roadmap shows: picked in the bar (or at the foot of the map); nil after a zoom of the person's own.
    var roadmapScale: RoadmapScale? = .year
    /// The stretch of time the Roadmap shows ("Aug 2026 – Jul 2027"), for the bar.
    var roadmapSpan: String?
    /// The Roadmap can't go further back, or further on: the bar's arrow that way is off.
    var roadmapStart = false
    var roadmapEnd = false
    /// The Roadmap has moved away from today.
    var roadmapAway = false

    /// Whether the screen shows the present (today, this week, this month, the current period).
    func showsPresent(_ today: DayKey) -> Bool {
        switch tab {
        case .day: selected == today
        case .week: selected.startOfWeek == today.startOfWeek
        case .month: month == today.startOfMonth
        case .analytics: periodOffset(today) == 0
        case .roadmap: !roadmapAway
        case .goals, .agent: true
        }
    }

    /// ← / →: the previous or next day, week, month or period of Analytics (`earliest`: the first day it goes back to).
    func step(_ direction: Int, today: DayKey, earliest: DayKey?) {
        switch tab {
        case .day: selected = selected.adding(days: direction)
        case .week: selected = selected.adding(days: 7 * direction)
        case .month: month = month.addingMonths(direction)
        case .analytics: stepPeriod(direction, today: today, earliest: earliest)
        case .roadmap: roadmapRequest = .step(direction, UUID())
        case .goals, .agent: break
        }
        if tab == .day || tab == .week { month = selected.startOfMonth }
    }

    /// A new task: written where the person is, if tasks are written there, else in Day.
    func newTask() {
        if !tab.isPlanner { tab = .day }
        composeRequest = true
    }

    /// Whether `page` is to open its field for a new task: it is on screen, and one was asked for (once).
    func takesComposeRequest(_ page: Tab) -> Bool {
        guard composeRequest, tab == page else { return false }
        composeRequest = false
        return true
    }

    /// The task `page` is to open for editing: it is on screen, and one was asked for (once).
    func takesEditRequest(_ page: Tab) -> String? {
        guard tab == page, let request = editRequest else { return nil }
        editRequest = nil
        return request.id
    }

    func openSettings(_ page: SettingsPage = .settings) {
        settingsPage = page
        showSettings = true
    }

    /// Speak, once the person has allowed the AI (it sends their voice and words to OpenAI and Claude); until then the
    /// question about it comes first, and Allow opens it.
    func speak() {
        if AIConsent.shared.granted { openSpeak() } else { askAI = .speak }
    }

    /// ⌥↑ / ⌥↓: move the picked task one place up or down its day (the visible list carries it out).
    var nudgeRequest: NudgeRequest?
}

/// "Do this to that task" — each request is new, even for the same task.
struct TaskRequest: Equatable {
    let id: String
    let nonce = UUID()
}

/// "Move that task one place up (-1) or down (+1)" — each request is new, even for the same task.
struct NudgeRequest: Equatable {
    let id: String
    let direction: Int
    let nonce = UUID()
}
