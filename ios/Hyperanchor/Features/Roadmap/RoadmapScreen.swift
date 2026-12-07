import SwiftUI

/// The Roadmap (RoadmapView.tsx): your days as one road, from the first thing you did to your last goal. Ahead of you a
/// strand runs to every goal; behind you lies what got done, as wide as it was hard. The next step stands over the road.
/// Drag and pinch to move along it; tap a goal or a stretch of the road and its panel opens (a sheet on iPhone, the
/// map's right side on iPad). The bar above names the days in view, steps earlier and later, and picks the scale.
struct RoadmapScreen: View {
    let user: AppUser
    @Environment(AppModel.self) private var app
    @Environment(Router.self) private var router
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pageTopInset) private var topInset
    @TextScale private var textScale: CGFloat
    @State private var model = RoadmapModel(scale: .year)
    /// The year back and ahead has come from the server.
    @State private var loaded = false
    /// Once drawn, a reload in the background never blanks the map.
    @State private var shown = false
    @State private var stackSize: CGSize = .zero

    var body: some View {
        let wide = sizeClass == .regular
        ZStack(alignment: .topLeading) {
            if shown, let world = model.world {
                RoadmapMapLayer(model: model)
                RoadmapScroller(model: model)
                RoadmapMarkerLayer(model: model, reduceMotion: reduceMotion)
                RoadmapAccessLayer(model: model, span: router.roadmapSpan)
                top(world, wide: wide)
                RoadmapCardLayer(model: model)
                if wide { RoadmapDrawerLayer(model: model, today: clock.today, reduceMotion: reduceMotion, follow: follow) }
                keys
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { model.setSize($0) }
        .clipped()
        .padding(.top, topInset)
        .background(Color.surface.ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .bottom)
        .sheet(isPresented: Binding(get: { !wide && model.selected != nil }, set: { if !$0 { model.close() } })) {
            RoadmapSheet(model: model, today: clock.today, follow: follow)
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
        .onChange(of: goals.steps) { rebuild() }
        .onChange(of: clock.today) { rebuild() }
        .onChange(of: AIOffer.shared.voice) { rebuild() }
        .onChange(of: router.roadmapRequest) { _, request in if let request { model.handle(request) } }
        .onChange(of: reduceMotion, initial: true) { _, calm in model.reduceMotion = calm }
        .onChange(of: wide, initial: true) { _, wide in model.setLayout(compact: !wide, textScale: mapScale) }
        .onChange(of: textScale) { model.setLayout(compact: !wide, textScale: mapScale) }
        .onAppear {
            model.adopt(RoadmapCamera.Scale(router.roadmapScale))
            model.onSpan = { [router] span, away in
                router.roadmapSpan = span
                router.roadmapAway = away
            }
            model.onScale = { [router] scale in router.roadmapScale = scale.router }
            model.start()
        }
        .onDisappear { model.stop() }
    }

    /// A keyboard, as the web's map has it (← →, T and Esc, which closes the panel, are the app's own commands): ↑ ↓
    /// earlier and later, + and − closer and further, 0 (or Home) the year.
    private var keys: some View {
        PageKeys(keys: [.up, .down, .plus, .plainPlus, .equals, .minus, .zero, .home],
                 active: app.keyboard.onPage && !TypingWatch.shared.active) { key in
            switch key {
            case .up: model.step(1)
            case .down: model.step(-1)
            case .minus: model.zoom(by: 0.5)
            case .zero, .home: model.year()
            default: model.zoom(by: 2)
            }
        }
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// The map's words grow with Dynamic Type up to XXL.
    private var mapScale: Double { min(Double(textScale), 21.0 / 17.0) }

    /// The road from what the stores hold, once the year back and ahead and the goals are in: the first view frames
    /// the whole of it.
    private func rebuild() {
        guard shown else { return }
        // the steps the AI suggested for the open goals that have it planning (on offer, not yet tasks)
        let planned = Set(goals.goals.filter { $0.ai && !$0.reached }.map(\.id))
        let steps = AIOffer.shared.voice == false ? [] : goals.steps.filter { planned.contains($0.goalId) }
        model.rebuild(RoadmapWorld.Source(today: clock.today, tasks: Array(store.tasks.values), goals: goals.goals, steps: steps))
    }

    /// Where the panel's link and the next step lead: a day in Tasks, a goal on Goals, or Goals itself.
    private func follow(_ link: RoadmapPanel.Link) {
        switch link {
        case .day(let day): router.open(day)
        case .goal(let id): router.openGoal(id)
        }
    }

    private func go(_ go: RoadmapNextStep.Go) {
        switch go {
        case .day(let day): router.open(day)
        case .goals: router.open(.goals)
        }
    }

    // MARK: The next step, over the road

    /// The next step and how today goes, over the road and centred on it, inside the map.
    private func top(_ world: RoadmapWorld, wide: Bool) -> some View {
        let width = model.size.width
        let x = RoadmapWorld.clamp((RoadmapScene.trunkX(width) - stackSize.width / 2).rounded(), 12, max(12, width - stackSize.width - 12))
        let y: Double = wide ? 20 : 12
        return RoadmapCap(max: max(0, width - 24)) {
            VStack(spacing: wide ? 10 : 8) {
                RoadmapCap(max: 440) {
                    RoadmapBanner(next: RoadmapNextStep(world), wide: wide, reduceMotion: reduceMotion, onTick: { store.toggle($0) }, onGo: go)
                }
                RoadmapPill(today: RoadmapToday(world), wide: wide)
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            stackSize = size
            let x = RoadmapWorld.clamp((RoadmapScene.trunkX(width) - size.width / 2).rounded(), 12, max(12, width - size.width - 12))
            model.setStack(CGRect(x: x, y: y, width: size.width, height: size.height))
        }
        .offset(x: x, y: y)
    }
}

// MARK: - Layers

/// The road: repainted as the view moves, apart from the rest of the page.
private struct RoadmapMapLayer: View {
    let model: RoadmapModel
    @Environment(\.colorScheme) private var scheme

    private static let light = RoadmapInks(dark: false), dark = RoadmapInks(dark: true)

    var body: some View {
        RoadmapCanvas(scene: model.scene, inks: scheme == .dark ? Self.dark : Self.light)
    }
}

/// Where you stand, over the road (hidden when far off the map).
private struct RoadmapMarkerLayer: View {
    let model: RoadmapModel
    let reduceMotion: Bool

    var body: some View {
        let you = model.scene.you
        let off = you.y < -40 || you.y > model.size.height + 40
        RoadmapMarker(reduceMotion: reduceMotion)
            .position(x: you.x, y: you.y)
            .opacity(off ? 0 : 1)
    }
}

/// The map for VoiceOver, Voice Control and a keyboard (the web's `.sr-only` list): one element that steps earlier and
/// later, and a button for each goal (its name and date) on the goal where it shows. Touches go through to the map.
private struct RoadmapAccessLayer: View {
    let model: RoadmapModel
    let span: String?

    var body: some View {
        if let world = model.world {
            let scene = model.scene, size = model.size
            let top = model.stack.maxY + 8
            ZStack(alignment: .topLeading) {
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel("Roadmap")
                    .accessibilityValue(span ?? "")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: model.step(1)
                        case .decrement: model.step(-1)
                        @unknown default: break
                        }
                    }
                let goals = world.strands.map { ($0.goal, $0.name, $0.sub) } + world.reached.map { ($0.goal, $0.name, $0.sub) }
                ForEach(goals, id: \.0) { goal in
                    let at = scene.marks.first { $0.goal == goal.0 }?.center ?? CGPoint(x: scene.x0, y: top + 22)
                    Color.clear
                        .frame(width: 44, height: 44)
                        .position(x: RoadmapWorld.clamp(at.x, 22, max(22, size.width - 22)),
                                  y: RoadmapWorld.clamp(at.y, top + 22, max(top + 22, size.height - 22)))
                        .accessibilityElement()
                        .accessibilityLabel("\(goal.1): \(goal.2)")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { model.open(.goal(goal.0)) }
                }
            }
            .allowsHitTesting(false)
        }
    }
}

/// The card for a stretch under the pointer (iPad).
private struct RoadmapCardLayer: View {
    let model: RoadmapModel

    var body: some View {
        if let card = model.card, let world = model.world {
            let words = RoadmapWords.card(world, card.stretch)
            Group {
                switch card.side {
                case .bottom:
                    RoadmapHoverCard(words: words)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .padding(12)
                case .left:
                    RoadmapHoverCard(words: words)
                        .frame(width: 0, height: 0, alignment: .topLeading)
                        .offset(x: card.x, y: card.y)
                case .right:
                    RoadmapHoverCard(words: words)
                        .frame(width: 0, height: 0, alignment: .topTrailing)
                        .offset(x: card.x, y: card.y)
                }
            }
            .transition(.opacity.animation(.easeOut(duration: 0.14)))
            .animation(.easeOut(duration: 0.12), value: card)
        }
    }
}

/// iPad: the panel along the map's right side, sliding in (fading, with Reduce Motion).
private struct RoadmapDrawerLayer: View {
    let model: RoadmapModel
    let today: DayKey
    let reduceMotion: Bool
    let follow: @MainActor (RoadmapPanel.Link) -> Void
    @State private var kept: RoadmapPanel?

    var body: some View {
        let panel = model.world.flatMap { w in model.selected.map { RoadmapPanel($0, world: w, today: today) } }
        ZStack(alignment: .trailing) {
            if model.selected != nil, let shown = panel ?? kept {
                RoadmapDrawer {
                    RoadmapPanelView(panel: shown, sheet: false, canPrev: model.canShift(-1), canNext: model.canShift(1),
                                     onShift: model.shift, onClose: model.close, onLink: follow, onBar: model.openDay)
                }
                .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .offset(x: 28)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .animation(reduceMotion ? Motion.reduced : RoadmapMotion.panel, value: model.selected != nil)
        .onChange(of: panel, initial: true) { _, p in if let p { kept = p } }
    }
}

/// iPhone: the panel as a sheet, half the screen at first with the road above it still in reach; pulled up, all of it.
private struct RoadmapSheet: View {
    let model: RoadmapModel
    let today: DayKey
    let follow: @MainActor (RoadmapPanel.Link) -> Void
    @State private var kept: RoadmapPanel?

    var body: some View {
        let panel = model.world.flatMap { w in model.selected.map { RoadmapPanel($0, world: w, today: today) } }
        Group {
            if let shown = panel ?? kept {
                RoadmapPanelView(panel: shown, sheet: true, canPrev: model.canShift(-1), canNext: model.canShift(1),
                                 onShift: model.shift, onClose: model.close, onLink: follow, onBar: model.openDay)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { model.setSheet($0) }
        .onChange(of: panel, initial: true) { _, p in if let p { kept = p } }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .presentationBackground(.elevated)
        .presentationCornerRadius(Tokens.Radius.card + 8)
    }
}
