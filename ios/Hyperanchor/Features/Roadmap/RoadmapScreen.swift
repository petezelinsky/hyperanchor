import SwiftUI

/// The Roadmap (RoadmapView.tsx): one road that goes straight up from where you stand, and a way of its own to every goal
/// ahead; behind you, what got done. From afar only the main things stand on it; coming nearer, the steps and what is in the
/// way come up. A tap on any of it opens its goal: in a sheet on iPhone, in a panel at the map's right side on iPad, and the
/// map is then that goal's own road.
///
/// The keyboard (iPad): + and − come nearer and go further off, 0 shows all of it, ↑ and ↓ go from goal to goal, Return opens
/// the one you are on the way to, Esc closes it, T comes back to where you are.
struct RoadmapScreen: View {
    let user: AppUser
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(Preferences.self) private var prefs
    @Environment(\.narrowWindow) private var narrow
    /// The pages' row at the screen's foot: the map goes on under it.
    @Environment(\.pageTabsRoom) private var row
    /// iPhone: how far this page is turned to from the goals beside it.
    @Environment(\.goalsTurn) private var turn
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @TextScale(relativeTo: .body) private var text: CGFloat

    @State private var map = RoadmapMap()
    /// Once drawn, a reload in the background never blanks the map.
    @State private var shown = false
    /// Why there is nothing to draw it from.
    @State private var trouble: Trouble?
    @State private var trying = false
    @State private var size = CGSize.zero
    /// iPad: how far the panel's edge has been pulled, while a finger holds it.
    @State private var drag: CGFloat = 0
    /// A goal in its own sheet, or a new one.
    @State private var edited: RoadmapEdited?
    /// The AI was allowed before its question spoke of the obstacles here: they are asked about once, over the road.
    @State private var asking = false

    private enum Trouble: Equatable { case offline, goals, tasks }

    /// It is the page on screen, and not beside the goals out of sight (iPhone, `GoalsPager`).
    private var here: Bool { router.tab == .roadmap }
    private var today: DayKey { clock.today }
    /// The year behind and the one ahead: enough to draw it by. What is further off comes after.
    private var year: ClosedRange<DayKey> { today.adding(days: -365)...today.adding(days: 365) }
    private var act: RoadmapActions { RoadmapActions(app: app, store: store, goals: goals, map: map, today: today, phone: narrow) }
    private var empty: Bool { map.world.map { $0.goals.isEmpty && $0.reached.isEmpty } ?? true }

    var body: some View {
        ZStack {
            Color.clear
            if shown {
                RoadmapCanvas(map: map)
                    .overlay(alignment: .bottom) { if narrow { foot } }
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(.opacity)
            } else if let trouble {
                failed(trouble)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // The map fades before it gets to the pages' row, under the tools.
        .overlay { if row > 0 { PageGround() } }
        .pageGround(nil)
        // (Over the page, not in it: high over the sheet on a small phone, they would push the page up when the keyboard
        // takes the room under it.)
        .overlay(alignment: .bottomTrailing) {
            ZStack {
                if shown, !empty, !map.route {
                    RoadmapTools(map: map, tall: !narrow)
                        .toastInset(narrow ? row + (map.away == 0 ? 44 : 98) : 0)
                        .transition(.opacity)
                }
            }
            .padding(.trailing, 16 + (narrow || map.open == nil ? 0 : side))
            .modifier(RoadmapRise(map: map))
            .animation(.easeOut(duration: Tokens.Motion.fast), value: map.route)
        }
        // A route has the names at its right: the way back to where you are is at its left, where only the days stand.
        .overlay(alignment: .bottomLeading) {
            ZStack {
                if shown, map.route { RoadmapTools(map: map, zoom: false) }
            }
            .padding(.leading, 16)
            .modifier(RoadmapRise(map: map))
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
        // (The keyboard is the panel's: the map stays as it is under it.)
        .ignoresSafeArea(.keyboard)
        // Under a route a new step is written right under the road it goes onto: its line comes out from behind the sheet with
        // the keyboard, and goes back there with it.
        .overlay(alignment: .bottom) {
            if map.afloat, let now = map.opened, case .goal(let g, _, _) = now.what {
                RoadmapWriter(goal: g.id, now: now.now, map: map, act: act, surface: .surface, foot: 8, riding: true)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
        }
        .onChange(of: Room(size: size, text: text, narrow: narrow, side: side, row: row), initial: true) { was, room in
            map.fit(room.size, scale: min(1.35, max(0.9, room.text)), sheet: room.narrow, side: room.side, row: room.row,
                    softly: was.size == room.size && drag == 0)
        }
        .background(Color.surface.ignoresSafeArea())
        .background { keys }
        .roadmapSide(map, on: shown && !narrow, area: size.width, drag: $drag, act: act, onEdit: edit)
        .roadmapSheet(map, on: narrow, act: act, edited: $edited, onEdit: edit)
        .roadmapGoalSheet($edited, inPanel: false, act: act)
        .obstaclesQuestion(isPresented: $asking)
        .feelsOpening(map.open != nil || asking)
        .task(id: Visit(today: today, here: here)) { await load() }
        .modifier(Changes(tasks: store.index, goals: goals.goals, obstacles: obstacles, ideas: app.plans?.ideas ?? [:], own: prefs.obstacles,
                          waved: app.obstacles?.waved ?? [], today: today, rebuild: rebuild))
        .onChange(of: shown) { rebuild() }
        .onChange(of: goals.ready) { settle() }
        .task(id: here && shown && reads && AIConsent.shared.obstaclesUnasked) {
            guard here, shown, reads, AIConsent.shared.obstaclesUnasked else { return }
            // (The road is there first. With something open over it by then, the question waits for the next visit.)
            try? await Task.sleep(for: .seconds(1))
            if !Task.isCancelled, map.open == nil, edited == nil, !router.covered, router.askAI == nil { asking = true }
        }
        .onChange(of: Want(read: here && reads, look: here && goals.pendingCount == 0 && AIConsent.shared.knowsObstacles, goals: goals.goals, today: today), initial: true) { _, want in
            app.obstacles?.update(read: want.read, look: want.look, goals: want.goals, today: want.today)
        }
        .onChange(of: router.newGoalRequest) { _, request in if request != nil, here { newGoal() } }
        .onChange(of: router.roadmapRequest) { _, request in
            switch request {
            case .today?: map.today()
            case .close?: map.close()
            case nil: break
            }
        }
        // Asked for from an open goal: all of the road, and where on it that goal is.
        .task(id: shown && router.roadWanted != nil) {
            guard shown, router.roadWanted != nil else { return }
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 60 : 320))
            guard !Task.isCancelled, map.world != nil, let goal = router.takeRoad() else { return }
            map.point(at: goal)
        }
        // A goal's route: the bar on top gives its place to the route's banner.
        .onChange(of: map.route, initial: true) { _, on in router.roadmapRoute = on ? map : nil }
        // A goal open in its own sheet: the app's plain keys stand aside (the goal's own are Esc and ⌘↵).
        .onChange(of: edited != nil) { _, open in if here { router.goalOpen = open } }
        .modifier(RoadLaid(share: turn?.road ?? 1) { map.lay($0 < 1 ? max(0, $0) : nil) })
        .onAppear(perform: start)
        .onDisappear {
            router.goalOpen = false
            router.roadmapRoute = nil
            app.obstacles?.update(read: false, look: false, goals: goals.goals, today: today)
        }
    }

    /// The sheet floats over the screen's foot: no bit of the road looks out from under it.
    private var foot: some View {
        Color.surface
            .frame(height: 60)
            .opacity(map.open == nil ? 0 : 1)
            .animation(.easeOut(duration: Tokens.Motion.fast), value: map.open == nil)
            .allowsHitTesting(false)
    }

    private struct Room: Equatable {
        var size: CGSize
        var text: CGFloat
        var narrow: Bool
        var side: CGFloat
        var row: CGFloat
    }

    private struct Visit: Equatable {
        var today: DayKey
        var here: Bool
    }

    private struct Want: Equatable {
        var read, look: Bool
        var goals: [Goal]
        var today: DayKey
    }

    /// iPad: how wide the panel is, open or not.
    private var side: CGFloat {
        narrow || size.width == 0 ? 0 : RoadmapWidth.fit(RoadmapWidth.fit(prefs.roadmapWidth, in: size.width) - drag, in: size.width)
    }

    private func start() {
        map.onTick = { act.toggle($0) }
        map.onCatchUp = { act.move($0, to: today) }
        map.onNewGoal = newGoal
        map.onDaily = edit
        map.menu = { act.menu($0) }
        map.onLeave = { down in router.places.keep(.page(.roadmap), down.map { .init(at: CGPoint(x: 0, y: $0)) }) }
        // (With everything here already the map is on the page's first frame, as on any other page: here or in `load`,
        // whichever comes first.)
        settle(atOnce: true)
    }

    // MARK: What there is

    /// What Claude sees coming: where the server has it and the person allowed it, unless they turned it off.
    private var reads: Bool {
        AIOffer.shared.voice == true && AIConsent.shared.granted && prefs.obstacles && goals.ready && goals.goals.contains { !$0.reached }
    }
    private var obstacles: [Obstacle] { AIOffer.shared.voice == true && prefs.obstacles ? app.obstacles?.obstacles ?? [] : [] }

    private func load() async {
        settle(atOnce: true)
        // (Beside the goals it only sees to it that there is something to draw it from, so that the first turn brings a road and no
        // blank page; the server is asked anew once it comes on.)
        guard here else {
            await store.learn(year)
            return settle(atOnce: true)
        }
        await store.load(year)
        settle(asked: true)
        await store.loadEarlier(before: today)
        await store.load(today.adding(days: 366)...today.adding(days: 1096))
    }

    /// Drawn as soon as this device has the goals and the two years. `asked`: the server has just been asked for them;
    /// `atOnce`: the page is only opening.
    private func settle(asked: Bool = false, atOnce: Bool = false) {
        if atOnce, let place = router.places.take(.page(.roadmap), of: 0) { map.comesBack(down: place.at.y) }
        if store.knows(year), goals.ready {
            trouble = nil
            guard !shown else { return }
            withAnimation(atOnce ? nil : .easeOut(duration: Tokens.Motion.base)) { shown = true }
        } else if asked, !shown {
            trouble = !store.knows(year) ? (store.isOnline ? .tasks : .offline) : goals.loadError.map { $0 == .offline ? .offline : .goals }
        }
    }

    private func rebuild() {
        guard shown else { return }
        // (The road goes back a year, also when the app has read further by then, for Analytics. Only what was left undone is
        // older.)
        let from = year.lowerBound
        let tasks = store.index.sorted { $0.key < $1.key }.flatMap { day, tasks in day < from ? tasks.filter { !$0.done } : tasks }
        map.update(RoadmapWorld.Source(
            today: today, tasks: tasks, goals: goals.goals, obstacles: obstacles,
            ideas: app.plans?.ideas ?? [:], own: prefs.obstacles, hidden: Set(app.obstacles?.waved ?? [])))
    }

    /// Everything the road is built from: it is built anew when any of it changes.
    private struct Changes: ViewModifier {
        let tasks: [DayKey: [TaskItem]]
        let goals: [Goal]
        let obstacles: [Obstacle]
        let ideas: [String: [PlanIdea]]
        let own: Bool
        let waved: [String]
        let today: DayKey
        let rebuild: () -> Void

        func body(content: Content) -> some View {
            content
                .onChange(of: tasks) { rebuild() }
                .onChange(of: goals) { rebuild() }
                .onChange(of: obstacles) { rebuild() }
                .onChange(of: ideas) { rebuild() }
                .onChange(of: own) { rebuild() }
                .onChange(of: waved) { rebuild() }
                .onChange(of: today) { rebuild() }
                // (The map has its words set in type: in another language they are set anew.)
                .onChange(of: Language.shared.current) { rebuild() }
        }
    }

    // MARK: Goals

    private func edit(_ goal: Goal) { edited = RoadmapEdited(goal: goal, inPanel: narrow && map.open != nil) }

    private func newGoal() {
        guard shown, edited == nil else { return }
        edited = RoadmapEdited(goal: nil, inPanel: narrow && map.open != nil)
    }

    // MARK: The keyboard

    private var keys: some View {
        PageKeys(keys: [.up, .down, .enter, .plus, .plainPlus, .equals, .minus, .zero],
                 active: shown && edited == nil && app.keyboard.onPage && !TypingWatch.shared.active) { key in
            switch key {
            case .plus, .plainPlus, .equals: map.nudge(1)
            case .minus: map.nudge(-1)
            case .zero: map.all()
            case .up: if map.open == nil { map.openLead() } else { map.step(1) }
            case .down: if map.open == nil { map.openLead() } else { map.step(-1) }
            default: if map.open == nil { map.openLead() }
            }
        }
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    // MARK: Nothing to draw it from

    private func failed(_ trouble: Trouble) -> some View {
        VStack(spacing: 0) {
            Text(trouble == .offline ? tr("You’re offline.") : trouble == .goals ? tr("Couldn’t load your goals.") : tr("Couldn’t load your tasks."))
                .type(Tokens.Typography.headline, weight: .semibold)
                .foregroundStyle(.ink)
            Text(trouble == .offline ? tr("Your goals will show up when you’re back.") : tr("Something went wrong on our side. Try again in a moment."))
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .padding(.top, 4)
            Button(trying ? tr("Trying…") : tr("Try again")) {
                trying = true
                Task {
                    if !goals.ready { await goals.load(today: today, weekStart: prefs.weekStart, aiOffered: app.plansSteps) }
                    await load()
                    trying = false
                }
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(trying)
            .padding(.top, 20)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 360)
        .padding(.horizontal, 24)
        .padding(.bottom, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
