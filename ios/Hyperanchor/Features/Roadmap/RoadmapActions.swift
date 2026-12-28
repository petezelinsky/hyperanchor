import SwiftUI

/// What is done on the Roadmap to steps, to goals and to what is in their way (`addFromMap`, `moveFromMap`, `changeFromMap`
/// and the rest in the web's TaskApp): each says itself in a toast, with the way back, and is felt.
@MainActor
struct RoadmapActions {
    let app: AppModel
    let store: TaskStore
    let goals: GoalStore
    let map: RoadmapMap
    let today: DayKey
    /// The panel is a sheet (iPhone).
    let phone: Bool

    private var router: Router { app.router }
    private var tasks: TaskActions { TaskActions(store: store, toaster: app.toaster, today: today) }

    // MARK: Steps

    /// Ticked off, or opened again: "“Run 5 km” is done".
    func toggle(_ task: TaskItem) {
        let undo = store.toggle(task.id), title = TaskStore.quoted(task.title)
        Haptics.ticked(!task.done)
        tasks.show(.init(message: task.done ? tr("“{title}” is open again", ["title": title]) : tr("“{title}” is done", ["title": title]), undo: undo))
    }

    /// To another day, one of them or all the ones left behind.
    func move(_ list: [TaskItem], to day: DayKey) {
        guard let notice = store.moveSteps(list.map(\.id), to: day, today: today) else { return }
        Haptics.move()
        tasks.show(notice)
    }

    /// A step of the person's own, or the way round something in the way.
    func add(_ title: String, on day: DayKey, to goal: String) {
        guard let notice = store.addSteps([.init(goalId: goal, title: title, date: day)], today: today) else { return }
        map.added = notice.added
        Haptics.add()
        // (Written right under the road, it is seen to take its place on it.)
        if !(map.route && map.lift == .low) { tasks.show(notice) }
    }

    /// In Tasks, on its day.
    func open(_ task: TaskItem) { router.open(task) }

    func openWeek(_ first: Int) {
        router.select(DayKey(ordinal: first))
        router.tab = .week
    }

    func openToday() {
        router.goToToday(today)
        router.show(.day, today: today)
    }

    /// The task's own menu, as it has everywhere.
    func menu(_ task: TaskItem) -> TaskMenuItems {
        TaskMenuItems(
            task: task, today: today, router: router, goals: goals,
            toggle: { map.tick(task) },
            edit: {
                router.open(task)
                router.editRequest = TaskRequest(id: task.id)
            },
            setSize: { tasks.setSize(task, $0) },
            move: { move([task], to: $0) },
            delete: { tasks.delete(task) }
        )
    }

    // MARK: Goals

    /// Another day to be reached by.
    func change(_ goal: Goal, due: DayKey) {
        guard due != goal.due || goal.dueKind != .day else { return }
        goals.update(goal.id, GoalPatch(due: .on(due, .day)))
        Haptics.move()
        let undo = store.remember(tr("Date put back")) { [goals] in
            goals.update(goal.id, GoalPatch(due: GoalMath.Due(of: goal).patch))
            return true
        }
        tasks.show(.init(message: tr("Moved to {day}", ["day": TaskStore.dayLabel(due, today: today)]), undo: undo))
    }

    /// Reached, or open again. Reached, its card comes up over everything (`GoalMoment`), and as it goes, the goal goes
    /// behind you on the map.
    func reach(_ goal: Goal) {
        guard phone, !goal.reached, !UIAccessibility.isReduceMotionEnabled else { return mark(goal) }
        guard router.moment == nil else { return }
        let moment = GoalMoment(goal, steps: store.tasks.values.filter { $0.goalId == goal.id }, today: today, aiOffered: app.plansSteps,
                                from: nil, tall: GoalCardSize.height, side: 120)
        moment.onHome = { [weak moment] in
            mark(goal, felt: false)
            moment?.land(at: nil)
        }
        moment.onDone = { [router] in
            router.moment = nil
            GoalMomentWindow.hide()
        }
        GoalMomentWindow.show(moment, clock: app.clock)
        router.moment = moment
        AccessibilityNotification.Announcement(tr("Goal reached: {title}", ["title": goal.title])).post()
    }

    private func mark(_ goal: Goal, felt: Bool = true) {
        let reached = !goal.reached
        goals.update(goal.id, GoalPatch(reached: reached))
        if felt { if reached { Haptics.success() } else { Haptics.select() } }
        let undo = store.remember(reached ? tr("Goal is open again") : tr("Goal reached")) { [goals] in
            goals.update(goal.id, GoalPatch(reached: !reached))
            return true
        }
        tasks.show(.init(message: reached ? tr("Goal reached") : tr("Goal is open again"), undo: undo))
    }

    // MARK: In the way

    /// The one thing to do about it.
    func answer(_ h: RoadmapHurdle, _ goal: Goal) {
        switch h.remedy {
        case .add(let title, let n)?: add(title, on: DayKey(ordinal: n), to: goal.id)
        case .move(let task, let n)?: move([task], to: DayKey(ordinal: n))
        case .due(let n)?: change(goal, due: DayKey(ordinal: n))
        case nil: break
        }
    }

    /// Not an obstacle: taken off the Roadmap.
    func wave(_ h: RoadmapHurdle) {
        guard let obstacles = app.obstacles else { return }
        Haptics.remove()
        let toaster = app.toaster
        Task {
            if await !obstacles.remove(h) { toaster.show(tr("Couldn’t remove it just now. Try again in a moment.")) }
        }
        let undo = store.remember(tr("Obstacle put back")) {
            Task { await obstacles.restore(h) }
            return true
        }
        tasks.show(.init(message: tr("Obstacle removed"), undo: undo))
    }

    // MARK: Claude's steps

    func plan(_ g: RoadmapWorld.Ahead) { app.plans?.ask(g, today: today) }

    /// The steps on offer become tasks. Undo takes them out and has them on offer again.
    func take(_ g: RoadmapWorld.Ahead) {
        guard let plans = app.plans, case .offer(let ideas)? = plans.plan(g.id, today: today) else { return }
        let steps = ideas.map { TaskStore.MapStep(goalId: g.id, title: $0.title, date: $0.day, minutes: $0.minutes) }
        guard let notice = store.addSteps(steps, today: today, onUndo: { plans.offer(g.id, ideas) }) else { return }
        plans.drop(g.id)
        Haptics.add()
        tasks.show(notice)
    }

    func drop(_ g: RoadmapWorld.Ahead) { app.plans?.drop(g.id) }
}
