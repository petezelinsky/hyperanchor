import Observation
import SwiftUI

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
            case .day: tr("Day")
            case .week: tr("Week")
            case .month: tr("Month")
            case .goals: tr("Goals")
            case .roadmap: tr("Roadmap")
            case .analytics: tr("Analytics")
            case .agent: tr("Agent")
            }
        }

        /// Day, Week or Month: the planner (Tasks).
        var isPlanner: Bool { self == .day || self == .week || self == .month }
        var page: Page {
            switch self {
            case .day, .week, .month: .tasks
            // (The Roadmap is Goals' other half; in the iPad's sidebar it has a line of its own: `Router.page`.)
            case .goals, .roadmap: .goals
            case .analytics: .analytics
            case .agent: .agent
            }
        }

        /// The planner's switch.
        static let planner: [Tab] = [.day, .week, .month]
    }

    /// The sidebar's pages. On iPhone there are four of them, in the row at its foot: the Roadmap is beside the goals, and
    /// Analytics' place has the person's own page, with the way to Analytics on it.
    enum Page: String, Hashable, CaseIterable, Identifiable {
        case tasks, goals, roadmap, analytics, agent
        var id: String { rawValue }

        var label: String {
            switch self {
            case .tasks: tr("Tasks")
            case .goals: tr("Goals")
            case .roadmap: tr("Roadmap")
            case .analytics: tr("Analytics")
            case .agent: tr("Agent")
            }
        }
        /// Its name on iPhone.
        var phoneLabel: String { self == .analytics ? tr("Profile") : label }
    }

    /// Settings' own pages.
    enum SettingsPage: Hashable {
        case settings, account, shortcuts, claude, usage, notifications, calendar

        /// The card on Profile that it grows out of.
        var zoom: String { self == .account ? "person" : "settings" }
    }

    /// Why the AI question (AIConsent) is up over the page: once at the start, or before Speak or a plan while the AI is off.
    enum AIQuestion: Hashable, Identifiable {
        case first, speak, agent
        var id: Self { self }
        /// What asks, by the name the question has for it: it stands first there. (In English: it is looked up by it.)
        var feature: String? {
            switch self {
            case .first: nil
            case .speak: "Speak"
            case .agent: "Agent"
            }
        }
    }

    var tab: Tab {
        didSet {
            if tab.isPlanner { lastPlanner = tab }
            if tab == .goals || tab == .roadmap { lastGoals = tab }
            guard tab != oldValue else { return }
            // (the page that comes on says which tasks it shows)
            visibleTaskIDs = []
            places.opened(tab)
        }
    }
    /// The planner view Home goes back to.
    private(set) var lastPlanner: Tab = .day
    /// iPhone: which half of Goals was looked at last, the goals or their Roadmap.
    private(set) var lastGoals: Tab = .goals
    /// The pages are in the sidebar (iPad), not in the row at the screen's foot (MainView says).
    var wide = UIDevice.current.userInterfaceIdiom == .pad
    var page: Page { wide && tab == .roadmap ? .roadmap : tab.page }

    /// The day shown by Day (and whose week Week shows).
    var selected: DayKey
    /// The first day of the month Month shows.
    var month: DayKey
    /// Analytics' kind of period, and the day whose week, month or year it shows (nil: the one running now). Another kind
    /// keeps the day: from a week of March to March, and on to its year.
    var period: Stats.Period = .week
    var periodDay: DayKey?

    /// iPhone: how each page was left, for the way back to it from the pages' row.
    let places = PagePlaces()

    /// The old in-list filter (the web has none). Kept until Day and Week drop it.
    var query = ""

    var focus = false
    /// The task it was started on (nil: it starts with the day's first).
    @ObservationIgnored var focusFirst: String?
    var showSettings = false
    var showShortcuts = false
    /// The page Settings opens on.
    var settingsPage: SettingsPage = .settings
    @ObservationIgnored private(set) var settingsCard: Namespace.ID?
    /// Speak has the whole window (SpeakModel says).
    var showSpeak = false
    /// Opens it (AppModel sets this: Speak is one for each account).
    @ObservationIgnored var openSpeak: () -> Void = {}
    /// The AI question, over the page (Settings, Summarize and "Plan with AI" ask in their own sheets).
    var askAI: AIQuestion?
    /// The month to pick a day from (from the title).
    var showDayPicker = false
    /// Any task, by its words (from the title's menu, the sidebar and ⌘F).
    var showSearch = false
    var showAccount = false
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
        focus = false
        showSpeak = false
        closeAll()
        draft = ""
        places.clear()
    }

    /// Puts away what is open over the page, for the page itself (the widget's tap asks for today). Speak stays: words
    /// may be coming in.
    func closeAll() {
        showSettings = false
        askAI = nil
        showDayPicker = false
        showSearch = false
        showAccount = false
        goalPick = nil
    }

    /// A sheet, an open goal or the voice screen is over the page.
    var sheetOpen: Bool { showSettings || showDayPicker || showSearch || showSpeak || showAccount || goalOpen || goalPick != nil || roadmapSheet }
    /// Something is open over the page (a sheet, a goal, Focus, Speak): a shake stays out of the way.
    var covered: Bool { sheetOpen || focus }

    /// Opens a page (Tasks: the planner view last on screen).
    func open(_ page: Page) {
        switch page {
        case .tasks: tab = lastPlanner
        case .goals: tab = wide ? .goals : lastGoals
        case .roadmap: tab = .roadmap
        case .analytics: tab = .analytics
        case .agent: tab = .agent
        }
    }

    /// A goal to bring to the front on Goals (its name was tapped on a task, on the Roadmap…).
    var goalFocus: String?
    /// A goal is open over Goals: the app's plain keys stand aside (its own are Esc and ⌘↵).
    var goalOpen = false
    /// New goal, asked for from the bar, on Goals or on the Roadmap (each request is new).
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

    /// What the keyboard asks of the Roadmap: back to where you are (T), or its panel closed (Esc). Each request is new.
    enum RoadmapRequest: Equatable {
        case today(UUID)
        case close(UUID)
    }

    var roadmapRequest: RoadmapRequest?
    /// An open goal asked for the whole road. The Roadmap shows where on it that goal is.
    private(set) var roadWanted: String?

    func openRoad(at goal: String) {
        roadWanted = goal
        tab = .roadmap
    }

    func takeRoad() -> String? {
        defer { roadWanted = nil }
        return roadWanted
    }

    /// iPhone: the Roadmap's panel is up, in a sheet under the map. What opens over the page (a task's goals) opens over it.
    var roadmapSheet = false
    /// iPhone: the Roadmap shows one goal's route (its map). The bar on top gives its place to the route's banner.
    var roadmapRoute: RoadmapMap?

    /// Whether the screen shows the present (today, this week, this month, the current period).
    func showsPresent(_ today: DayKey) -> Bool {
        switch tab {
        case .day: selected == today
        case .week: selected.startOfWeek == today.startOfWeek
        case .month: month == today.startOfMonth
        case .analytics: periodOffset(today) == 0
        case .goals, .roadmap, .agent: true
        }
    }

    /// ← / →: the previous or next day, week, month or period of Analytics (`earliest`: the first day it goes back to).
    func step(_ direction: Int, today: DayKey, earliest: DayKey?) {
        switch tab {
        case .day: selected = selected.adding(days: direction)
        case .week: selected = selected.adding(days: 7 * direction)
        case .month: month = month.addingMonths(direction)
        case .analytics: stepPeriod(direction, today: today, earliest: earliest)
        case .goals, .roadmap, .agent: break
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

    /// `from`: a card of the page it is opened from, which it grows out of (iPhone's Profile).
    func openSettings(_ page: SettingsPage = .settings, from card: Namespace.ID? = nil) {
        settingsPage = page
        settingsCard = card
        showSettings = true
    }

    /// Where Speak's sign is on the page now, in the window: the night comes out of it.
    @ObservationIgnored var speakSign: CGPoint?
    /// Half as wide as it is, and how far the dots of its sign stand from each other.
    @ObservationIgnored var speakSize: (radius: CGFloat, dots: CGFloat) = (25, 4.6)

    /// A goal has just been reached, and its card has the screen to itself (`GoalMoment`).
    var moment: GoalMoment?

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
