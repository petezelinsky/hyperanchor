import SwiftUI

/// The Roadmap (RoadmapView.tsx): one road that goes up, like a navigator. Today is a line across the map and the arrow
/// on it is you; above it a line runs to each goal ahead, with its steps on it; below lies what got done. The next step
/// stands at the top of the map (on iPhone at its foot). Drag and pinch to move along it; tap a goal, a step, an obstacle
/// or a week behind you and its panel opens (a sheet on iPhone, the map's right side on iPad). The bar above names the
/// days in view and steps earlier and later; the zoom is in the bar on iPhone and at the map's foot on iPad.
struct RoadmapScreen: View {
    let user: AppUser
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(Toaster.self) private var toaster
    @Environment(Preferences.self) private var prefs
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pageTopInset) private var topInset
    @State private var map = RoadmapController(scale: .year)
    /// The year back and ahead has come from the server.
    @State private var loaded = false
    /// Once drawn, a reload in the background never blanks the map.
    @State private var shown = false
    @State private var bottomInset: CGFloat = 0

    private static let space = "roadmap.map"

    var body: some View {
        ZStack(alignment: .topLeading) {
            if shown, let world = map.world {
                RoadmapMapLayer(map: map)
                RoadmapScroller(map: map)
                RoadmapYouLayer(map: map)
                RoadmapAccessLayer(map: map, span: router.roadmapSpan, today: clock.today)
                chip(world)
                if !map.phone { zoom }
                RoadmapCardLayer(map: map, today: clock.today)
                if !map.phone { RoadmapSideLayer(map: map, panel: { panel(sheet: false) }, reduceMotion: reduceMotion) }
                keys
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .coordinateSpace(.named(Self.space))
        // iPhone: toasts float over the next step.
        .toastInset(map.phone && map.sel == nil && shown ? 68 + 16 + 8 : 0)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { map.setSize($0, phone: narrow) }
        .onChange(of: narrow) { map.setSize(map.size, phone: narrow) }
        .clipped()
        .padding(.top, topInset)
        .background(Color.surface.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .bottom)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
        .sheet(isPresented: Binding(get: { map.phone && map.sel != nil }, set: { if !$0 { map.close() } })) {
            RoadmapSheet(map: map) { panel(sheet: true) }
        }
        .task(id: clock.today) {
            let today = clock.today
            await store.load(today.adding(days: -365)...today.adding(days: 365))
            loaded = true
        }
        .onChange(of: loaded && goals.ready, initial: true) { _, ready in if ready { shown = true } }
        .onChange(of: shown) { rebuild() }
        .onChange(of: store.tasks) { rebuild() }
        .onChange(of: goals.goals) { rebuild() }
        .onChange(of: clock.today) { rebuild() }
        .onChange(of: showObstacles) { rebuild() }
        .onChange(of: app.obstacles?.obstacles) { rebuild() }
        .onChange(of: router.roadmapRequest) { _, request in if let request { handle(request) } }
        .onChange(of: obstacleWish, initial: true) { _, _ in lookForObstacles() }
        .onAppear(perform: start)
        .onDisappear { app.obstacles?.update(read: readObstacles, look: false, goals: goals.goals, today: clock.today) }
    }

    // MARK: Wiring

    private func start() {
        let scale = router.roadmapScale ?? .year
        router.roadmapScale = scale
        map.setScale(scale)
        map.measure = { s, f in RoadmapText.shared.width(s, f) }
        map.onSpan = { [router] label, start, end, away in
            router.roadmapSpan = label
            router.roadmapStart = start
            router.roadmapEnd = end
            router.roadmapAway = away
        }
        map.onScale = { [router] scale in router.roadmapScale = scale }
        map.planner = { [backend = app.session.backend, clock] goal, from, to in
            try await backend.planStretch(goalId: goal, today: clock.today, from: from, to: to)
        }
        rebuild()
    }

    private func handle(_ request: Router.RoadmapRequest) {
        switch request {
        case .step(let dir, _): map.shift(dir)
        case .today: map.today()
        case .zoom(let scale, _): map.setScale(scale)
        case .close: map.close()
        }
    }

    /// The map from what the stores hold, once the year back and ahead and the goals are in.
    private func rebuild() {
        guard shown else { return }
        map.rebuild(RoadmapWorld.Source(today: clock.today, tasks: Array(store.tasks.values), goals: goals.goals,
                                        obstacles: showObstacles ? app.obstacles?.obstacles ?? [] : []))
    }

    /// The AI is offered and allowed (the web's `aiGate.allowed`).
    private var ai: Bool { AIOffer.shared.voice == true && AIConsent.shared.granted }

    /// Obstacles show while the server offers the AI and the person keeps them on (Settings).
    private var showObstacles: Bool { AIOffer.shared.voice == true && prefs.obstacles }

    /// Claude may read them, and look for new ones, while the AI is allowed and there's an open goal.
    private var readObstacles: Bool { ai && prefs.obstacles && goals.ready && goals.goals.contains { !$0.reached } }

    private var obstacleWish: String { "\(readObstacles)|\(goals.pendingCount)|\(goals.goals.count)|\(clock.today)" }

    private func lookForObstacles() {
        app.obstacles?.update(read: readObstacles, look: goals.pendingCount == 0, goals: goals.goals, today: clock.today)
    }

    // MARK: Over the map

    /// The next step: at the top left of the map on iPad, at its foot on iPhone (where it goes while a sheet is open).
    private func chip(_ world: RoadmapWorld) -> some View {
        let phone = map.phone
        return RoadmapNextChip(world: world, phone: phone, onTick: tick, onOpen: {
            let q = world.queue.first
            if let id = q?.goal ?? world.goals.first?.id {
                map.open(.goal(id), row: q.map { "s:\($0.step.key)" })
            } else {
                router.open(.goals)
            }
        })
        .frame(maxWidth: phone ? .infinity : 380)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { map.setParts(chip: $0, zoom: map.zoomBox) }
        .padding(phone ? EdgeInsets(top: 0, leading: 16, bottom: 16 + bottomInset, trailing: 16)
                       : EdgeInsets(top: 20, leading: 20, bottom: 0, trailing: 20))
        .frame(maxWidth: phone ? .infinity : max(0, map.free), maxHeight: .infinity, alignment: phone ? .bottom : .topLeading)
        .opacity(phone && map.sel != nil ? 0 : 1)
        .allowsHitTesting(!(phone && map.sel != nil))
        .accessibilityHidden(phone && map.sel != nil)
    }

    private var zoom: some View {
        RoadmapZoom()
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { map.setParts(chip: map.chip, zoom: $0) }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }

    /// A keyboard, as the web's map has it (T and Esc are the app's own commands): ↑ ↓ later and earlier, ← → the goals
    /// in turn, + and − closer and further.
    private var keys: some View {
        PageKeys(keys: [.up, .down, .left, .right, .plus, .plainPlus, .equals, .minus],
                 active: app.keyboard.onPage && !TypingWatch.shared.active) { key in
            switch key {
            case .up: map.nudge(1)
            case .down: map.nudge(-1)
            case .left: map.step(-1)
            case .right: map.step(1)
            case .minus: map.zoom(by: 1 / 1.8)
            default: map.zoom(by: 1.8)
            }
        }
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    // MARK: The panel

    @ViewBuilder
    private func panel(sheet: Bool) -> some View {
        if let world = map.world, let sel = map.sel, let words = map.panel(today: clock.today) {
            let plan = sel.goal.flatMap { map.plans[$0] }
            RoadmapPanelView(
                panel: words, sheet: sheet, row: map.row, plan: plan, ai: ai,
                prevOff: !map.canStep(-1), nextOff: !map.canStep(1),
                onPrev: { map.step(-1) }, onNext: { map.step(1) }, onClose: { map.close() },
                onPlan: { if let id = sel.goal { map.plan(id) } },
                onTake: {
                    guard let id = sel.goal, let ideas = plan?.ideas else { return }
                    add(ideas.map { TaskStore.MapStep(goalId: id, title: $0.title, date: $0.day, minutes: $0.minutes) })
                    map.drop(id)
                },
                onSkip: { if let id = sel.goal { map.drop(id) } },
                onFix: { h in
                    add([TaskStore.MapStep(goalId: h.o.goalId, title: h.o.step, date: DayKey(ordinal: max(world.NOW, h.n - 7)), minutes: nil)])
                },
                onRemove: removeObstacle)
            .id(sel)
        }
    }

    // MARK: What the map does to tasks

    /// Steps from the map become tasks (Claude's for a goal's open stretch, or the one round an obstacle): one toast,
    /// one Undo.
    private func add(_ steps: [TaskStore.MapStep]) {
        guard let notice = store.addSteps(steps, today: clock.today) else { return }
        show(notice)
    }

    /// The next step ticked off on the chip: "“Run 5 km” is done", with Undo.
    private func tick(_ task: TaskItem) {
        let step = store.toggle(task.id)
        show(TaskStore.Notice(message: "“\(task.title)” is done", undo: step))
    }

    /// An obstacle that isn't the person's, taken off the Roadmap. Undo puts it back.
    private func removeObstacle(_ o: Obstacle) {
        guard let obstacles = app.obstacles else { return }
        Task {
            if await !obstacles.remove(o) { toaster.show("Couldn’t remove it just now. Try again in a moment.") }
        }
        let step = store.remember("Obstacle put back") {
            Task { await obstacles.restore(o) }
            return true
        }
        show(TaskStore.Notice(message: "Obstacle removed", undo: step))
    }

    private func show(_ notice: TaskStore.Notice) {
        guard let step = notice.undo else { return toaster.show(notice.message) }
        toaster.show(notice.message, action: "Undo") { [store] in _ = store.undo(step) }
    }
}
