import SwiftUI

/// Goals (`GoalsView.tsx`): as many as a person needs, each a card — the days left the large number, a bar a week. The
/// goals in progress stand in the order they were written down: on iPad on one grid, every card upright, whole and the
/// same size (`GoalGrid`), as many to a row as fit; on iPhone (and in a window narrower than 560 points) in a row to
/// swipe, the first under the page's name and the next showing its edge. Under them, apart, on a shelf of the quieter
/// paper, the goals reached, the latest first, a tile each: one row of them (three, one above another, on iPhone), Show
/// all for the rest. New goal is in the bar (and N); with nothing in progress an empty card stands first. A card or a tile
/// opens its goal in a sheet (`GoalSheet`), which grows out of it.
struct GoalsScreen: View {
    let user: AppUser
    @Environment(GoalStore.self) private var goals
    @Environment(TaskStore.self) private var tasks
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The sheet grows out of a card or a tile, and folds back onto it.
    @Namespace private var zoom
    /// A goal reached goes from its card to its tile, and back.
    @Namespace private var fly

    @State private var opened: Opened?
    /// What happens once the sheet is gone: a goal reached or deleted, a new card shown, the way to Tasks.
    @State private var afterClose: (() -> Void)?
    /// A goal being reached (ink rises through its card) or coming back from the shelf (the ink drains).
    @State private var wash: Wash?
    /// A goal being deleted: its card drops out (the others close up behind it).
    @State private var dropping: String?
    /// A goal reached on its way from its card to its tile (it lands on the shelf whole, not fading in).
    @State private var flying: String?
    /// Every goal reached in view, not only the latest row of them.
    @State private var allReached = false
    /// The card or the tile the keyboard is on (iPad with a keyboard): it lifts.
    @State private var selected: String?
    /// The card the row (iPhone) shows first.
    @State private var railAt: String?
    /// A card or a tile to bring into view.
    @State private var reveal: Reveal?
    @State private var width: CGFloat = 0
    @State private var reachedCount = 0
    /// The goals are being read again ("Try again").
    @State private var trying = false
    /// The first goal, just written on the empty card: until its sheet is gone, its card is the one the sheet came from.
    @State private var born: String?

    struct Opened: Identifiable {
        /// The card or the tile it was opened from ("new" for a new goal).
        let id: String
        let goal: Goal?
        let toDone: Bool
        /// It grows out of a card or a tile on the page (not a new goal asked for from the bar).
        let zooms: Bool
    }

    struct Wash: Equatable {
        let id: String
        /// Rising (being reached); false: draining (coming back).
        let on: Bool
        let reachedAt: String
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let goal: Goal?
    }

    struct Reveal: Equatable {
        let id: String
        var anchor: UnitPoint?
        let request = UUID()
    }

    private static let newKey = "new"

    private var today: DayKey { clock.today }
    private var aiOffered: Bool { AIOffer.shared.usage?.features?.goals != false }
    private var wide: Bool { !narrow && width >= GoalGrid.wide }
    private var grid: GoalGrid.Grid { GoalGrid.grid(width) }

    // MARK: What there is

    /// While ink rises through its card, a goal reached stays on the grid; it goes to the shelf once the card is inked.
    private func isReached(_ g: Goal) -> Bool { g.reached && !(wash?.id == g.id && wash?.on == true) }

    private var active: [Goal] { goals.goals.filter { !isReached($0) } }
    private var reached: [Goal] { goals.goals.filter(isReached).sorted(by: GoalMath.latestReached) }

    /// The goals in progress in the order they were written down; with none, the empty card for the next one.
    private var items: [Item] {
        let list = active.map { Item(id: $0.id, goal: $0) }
        return list.isEmpty ? [Item(id: Self.newKey, goal: nil)] : list
    }

    /// How many goals reached the shelf shows before Show all: a row of the grid's columns, or three on iPhone.
    private var limit: Int { wide ? grid.cols : GoalGrid.phoneTiles }
    private var onShelf: [Goal] {
        let all = reached
        return allReached && all.count > limit ? all : Array(all.prefix(limit))
    }

    private func faceModel(_ goal: Goal?, linked: [String: [TaskItem]]) -> GoalFaceModel {
        guard let g = goal else { return .empty(today: today) }
        let progress = GoalMath.goalProgress(g, steps: linked[g.id] ?? [], today: today)
        return GoalFaceModel(goal: g, progress: progress, today: today, aiOffered: aiOffered, won: g.reached && wash?.id != g.id)
    }

    /// The reached face the ink uncovers while `item` is being reached or comes back from the shelf.
    private func washed(_ model: GoalFaceModel, _ item: Item) -> (Bool, GoalFaceModel)? {
        guard let wash, wash.id == item.id else { return nil }
        var face = model
        face.won = true
        face.big = nil
        face.reachedAt = wash.reachedAt
        return (wash.on, face)
    }

    // MARK: Page

    var body: some View {
        Group {
            if !goals.ready {
                if let error = goals.loadError { failed(error) } else { Color.clear }
            } else {
                page
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.surface)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sheet(item: $opened, onDismiss: {
            born = nil
            let run = afterClose
            afterClose = nil
            run?()
        }) { o in
            GoalSheet(goal: o.goal, toDone: o.toDone) { end in ended(end) }
                .modifier(GoalZoomIn(id: o.id, namespace: zoom, on: o.zooms))
                .modifier(GoalSheetSizing())
        }
        .sensoryFeedback(.success, trigger: reachedCount)
        .onChange(of: router.goalFocus, initial: true) { _, _ in takeFocus() }
        .onChange(of: goals.ready) { _, _ in takeFocus() }
        .onChange(of: router.newGoalRequest) { _, request in if request != nil { newGoal() } }
        // A goal open: the app's plain keys stand aside (the goal's own are Esc and ⌘↵).
        .onChange(of: opened != nil) { _, open in router.goalOpen = open }
        .onDisappear { router.goalOpen = false }
    }

    /// The goals couldn't be read and none are kept here yet.
    private func failed(_ error: GoalStore.LoadError) -> some View {
        let offline = error == .offline
        return VStack(spacing: 0) {
            Text(offline ? "You’re offline." : "Couldn’t load your goals.")
                .type(Tokens.Typography.headline, weight: .semibold)
                .foregroundStyle(.ink)
            Text(offline ? "Your goals will show up when you’re back." : "Something went wrong on our side. Try again in a moment.")
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .padding(.top, 4)
            Button(trying ? "Trying…" : "Try again") {
                trying = true
                Task {
                    await goals.load(today: today, weekStart: prefs.weekStart, aiOffered: model.plansSteps)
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
    }

    private var page: some View {
        let linked = Dictionary(grouping: tasks.tasks.values.filter { $0.goalId != nil }) { $0.goalId ?? "" }
        let items = self.items
        let reached = self.reached
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if width > 0 {
                        Group {
                            if wide { gridOfCards(items, linked: linked) } else { row(items, linked: linked) }
                        }
                        // A card coming back from the shelf travels over its paper.
                        .zIndex(wash?.on == false ? 1 : 0)
                        if !reached.isEmpty { shelf(reached, linked: linked) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .pageTopMargin()
            .background { keys(items) }
            .onChange(of: reveal) { _, r in
                guard let r else { return }
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { proxy.scrollTo(r.id, anchor: r.anchor) }
            }
        }
        // Show all and Show less: the rest of the tiles come and go.
        .animation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion), value: allReached)
    }

    /// How goals work, before the first one (under the empty card).
    private var hint: some View {
        Text("As many goals as you need. Each one moves by small steps you tick off in Tasks.")
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    // MARK: iPad: the grid

    private func gridOfCards(_ items: [Item], linked: [String: [TaskItem]]) -> some View {
        let g = grid
        let columns = Array(repeating: GridItem(.fixed(g.w), spacing: GoalGrid.gap, alignment: .topLeading), count: g.cols)
        return VStack(alignment: .leading, spacing: 28) {
            LazyVGrid(columns: columns, alignment: .leading, spacing: GoalGrid.gap) {
                ForEach(items) { item in card(item, k: g.k, linked: linked) }
            }
            // From the left edge, as wide as its columns (a card stops growing at 300 points; the room left stays at the right).
            .frame(width: CGFloat(g.cols) * g.w + CGFloat(g.cols - 1) * GoalGrid.gap)
            if goals.goals.isEmpty { hint.frame(width: g.w) }
        }
        .padding(EdgeInsets(top: GoalGrid.top, leading: GoalGrid.side, bottom: 24, trailing: GoalGrid.side))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("In progress")
    }

    // MARK: iPhone: the row

    private func row(_ items: [Item], linked: [String: [TaskItem]]) -> some View {
        let k = GoalGrid.railScale(width)
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: GoalGrid.railGap) {
                    ForEach(items) { item in card(item, k: k, linked: linked) }
                }
                .scrollTargetLayout()
                .padding(.top, GoalGrid.top)
                .padding(.bottom, 24)
            }
            .contentMargins(.horizontal, GoalGrid.side, for: .scrollContent)
            // A flick goes as far as it is thrown; wherever it stops, a card stands at the edge.
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollPosition(id: $railAt, anchor: .leading)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .accessibilityElement(children: .contain)
            .accessibilityLabel("In progress")
            .accessibilityIdentifier("goals.row")
            if goals.goals.isEmpty {
                hint
                    .frame(width: GoalCardSize.width * k)
                    .padding(.horizontal, GoalGrid.side)
                    .padding(.bottom, 24)
            }
        }
    }

    // MARK: A card

    /// A card at `k` of its full size that opens its goal, with its weeks over its foot opening what was done.
    private func card(_ item: Item, k: CGFloat, linked: [String: [TaskItem]]) -> some View {
        let model = faceModel(item.goal, linked: linked)
        let washing = washed(model, item)
        return ZStack(alignment: .bottom) {
            Button { open(item) } label: {
                GoalCard(model: model, chevron: item.goal != nil, lifted: selected == item.id, wash: washing?.0, washed: washing?.1,
                         drainAfter: Tokens.Motion.turn)
                    .modifier(GoalZoomSource(id: born == item.id ? Self.newKey : item.id, namespace: zoom))
            }
            .buttonStyle(GoalCardPress())
            if item.goal != nil {
                Button { open(item, toDone: true) } label: {
                    Color.clear
                        .frame(height: 70)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GoalWeeksPress(won: model.won))
                .padding(.leading, 18)
                .padding(.trailing, 16)
                .padding(.bottom, 19)
                .accessibilityHidden(true)
            }
        }
        .frame(width: GoalCardSize.width, height: GoalCardSize.height)
        .scaleEffect(k, anchor: .topLeading)
        .frame(width: GoalCardSize.width * k, height: GoalCardSize.height * k, alignment: .topLeading)
        // Coming back from its tile, the card unfolds from the tile's height: it is cut to the box it flies in.
        .frame(minWidth: 0, idealWidth: GoalCardSize.width * k, maxWidth: GoalCardSize.width * k,
               minHeight: 0, idealHeight: GoalCardSize.height * k, maxHeight: GoalCardSize.height * k, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: returning(item.id) ? Tokens.Radius.card * k : 0, style: .continuous).inset(by: returning(item.id) ? 0 : -60))
        .modifier(GoalFlight(id: item.goal?.id, namespace: fly, on: !reduceMotion))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.goal?.title ?? "New goal")
        .accessibilityValue(item.goal == nil ? "" : model.spoken(today: today))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(item) }
        .accessibilityActions {
            if item.goal != nil {
                Button("What was done") { open(item, toDone: true) }
            }
        }
        .accessibilityIdentifier(item.goal == nil ? "goals.new" : "goals.card")
        .id(item.id)
        .zIndex(wash?.id == item.id ? 1 : 0)
        .transition(dropping == item.id && !reduceMotion
            ? .asymmetric(insertion: .opacity, removal: .opacity.combined(with: .offset(y: 16)).combined(with: .scale(scale: 0.95)))
            // A card coming back from its tile is the tile unfolding; a card that went to the shelf gives way to its tile.
            : .asymmetric(insertion: returning(item.id) && !reduceMotion ? .identity : .opacity,
                          removal: .opacity.animation(.easeOut(duration: reduceMotion ? Tokens.Motion.reduced : Tokens.Motion.fast))))
    }

    // MARK: The shelf

    /// The goals reached, apart from the ones in progress: on the quieter paper, which runs on to the foot of the page.
    private func shelf(_ reached: [Goal], linked: [String: [TaskItem]]) -> some View {
        let shown = onShelf
        let more = reached.count > limit
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                HStack(spacing: 7) {
                    Text("Reached")
                        .type(Tokens.Typography.footnote, weight: .semibold)
                        .foregroundStyle(.ink)
                    Text(GoalWords.number(reached.count))
                        .type(Tokens.Typography.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if more {
                    Button {
                        allReached.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text(allReached ? "Show less" : "Show all")
                            Image(systemName: "chevron.down")
                                .font(.icon(10))
                                .foregroundStyle(.ink3)
                                .rotationEffect(.degrees(allReached ? 180 : 0))
                        }
                        .type(Tokens.Typography.footnote, weight: .medium)
                        .foregroundStyle(.ink)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("goals.showAll")
                }
            }
            .frame(minHeight: 28)
            .padding(.vertical, more ? -8 : 0)
            tiles(shown, linked: linked)
                .padding(.top, wide ? 14 : 12)
        }
        .padding(EdgeInsets(top: wide ? 14 : 12, leading: GoalGrid.side, bottom: wide ? 32 : 28, trailing: GoalGrid.side))
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            // The paper goes on under the page's foot (and under a pull past it).
            Color.canvas
                .frame(height: 6000)
                .hairline(.top)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("goals.shelf")
    }

    @ViewBuilder
    private func tiles(_ shown: [Goal], linked: [String: [TaskItem]]) -> some View {
        if wide {
            // On the grid's columns, a row at a time; the tiles of a row are as tall as the tallest.
            let g = grid
            let rows = stride(from: 0, to: shown.count, by: g.cols).map { Array(shown[$0..<min($0 + g.cols, shown.count)]) }
            Grid(alignment: .topLeading, horizontalSpacing: GoalGrid.gap, verticalSpacing: GoalGrid.gap) {
                // (A row is known by its place: with a new first tile it is the same row, and its tiles slide over.)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(row) { goal in
                            tile(goal, k: g.k, linked: linked)
                                .frame(width: g.w)
                                .frame(minHeight: 124, maxHeight: .infinity)
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 10) {
                ForEach(shown) { goal in
                    tile(goal, k: 1, linked: linked)
                        .frame(minHeight: 100)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func tile(_ goal: Goal, k: CGFloat, linked: [String: [TaskItem]]) -> some View {
        let model = faceModel(goal, linked: linked)
        let item = Item(id: goal.id, goal: goal)
        return Button { open(item) } label: {
            GoalTile(model: model, k: k, lifted: selected == goal.id)
                .modifier(GoalZoomSource(id: goal.id, namespace: zoom))
        }
        .buttonStyle(GoalCardPress())
        .modifier(GoalFlight(id: goal.id, namespace: fly, on: !reduceMotion))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal.title)
        .accessibilityValue(model.spoken(today: today))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(item) }
        .accessibilityIdentifier("goals.tile")
        .id(goal.id)
        .transition(.asymmetric(insertion: flying == goal.id && !reduceMotion ? .identity : .opacity,
                                removal: .opacity.animation(.easeOut(duration: reduceMotion ? Tokens.Motion.reduced : Tokens.Motion.fast))))
    }

    /// The goal whose card is coming back from the shelf.
    private func returning(_ id: String) -> Bool { wash?.id == id && wash?.on == false }

    // MARK: Keys

    /// A keyboard (`PageKeys`): ← → ↑ ↓ go through the cards and on to the tiles, as they stand in rows (the first press
    /// finds the first card), ↵ or Space opens the one the keyboard is on, N writes a new goal. Not while a goal is open,
    /// something else covers the page or a field is being typed in.
    private func keys(_ items: [Item]) -> some View {
        PageKeys(keys: wide ? [.left, .right, .up, .down, .enter, .space, .new] : [.new],
                 active: opened == nil && model.keyboard.onPage && !TypingWatch.shared.active) { key in
            switch key {
            case .new: newGoal()
            case .enter, .space:
                if let selected, let item = item(selected, in: items) { open(item, keepSelection: true) }
            default:
                let arrow: GoalGrid.Arrow = key == .left ? .left : key == .right ? .right : key == .up ? .up : .down
                go(arrow, items)
            }
        }
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    /// The card or the tile with `id`.
    private func item(_ id: String, in items: [Item]) -> Item? {
        if let card = items.first(where: { $0.id == id }) { return card }
        return onShelf.first { $0.id == id }.map { Item(id: $0.id, goal: $0) }
    }

    private func go(_ arrow: GoalGrid.Arrow, _ items: [Item]) {
        let all = items.map(\.id) + onShelf.map(\.id)
        guard !all.isEmpty else { return }
        let at = selected.flatMap { all.firstIndex(of: $0) }
        let next = at.map { GoalGrid.step($0, arrow, cards: items.count, tiles: onShelf.count, cols: grid.cols) } ?? 0
        selected = all[next]
        reveal = Reveal(id: all[next])
    }

    // MARK: Opening and closing

    private func open(_ item: Item, toDone: Bool = false, keepSelection: Bool = false) {
        guard opened == nil, wash == nil else { return }
        if !keepSelection { selected = nil }
        opened = Opened(id: item.id, goal: item.goal, toDone: toDone && item.goal != nil, zooms: true)
    }

    /// New goal (the bar's button, N): from the empty card when it stands on the page; otherwise the sheet comes up on its
    /// own, and the new card is shown once it is kept.
    private func newGoal() {
        guard goals.ready, opened == nil, wash == nil else { return }
        if let empty = items.first(where: { $0.goal == nil }) { return open(empty) }
        selected = nil
        opened = Opened(id: Self.newKey, goal: nil, toDone: false, zooms: false)
    }

    private func close(then: (() -> Void)? = nil) {
        afterClose = then
        opened = nil
    }

    private func ended(_ end: GoalSheet.End) {
        switch end {
        case .closed:
            close()
        case .saved(let goal, let isNew):
            if isNew, opened?.zooms == true { born = goal.id }
            close { if isNew { show(goal.id) } }
        case .reach(let goal):
            close { reach(goal) }
        case .delete(let goal):
            close { drop(goal) }
        case .openTasks:
            close {
                router.goToToday(today)
                router.show(.day)
            }
        }
    }

    /// Brings a card or a tile into view: on iPhone its card first in the row, the page back at the top.
    private func show(_ id: String, anchor: UnitPoint? = nil) {
        if !wide, items.contains(where: { $0.id == id }) {
            withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { railAt = id }
        }
        reveal = Reveal(id: id, anchor: anchor)
    }

    /// Reached: ink rises through the card; then its tile goes to the first place on the shelf while the others make
    /// room. Opened again: the card comes back from its tile to its place, inked, and the ink drains. With Reduce Motion
    /// nothing flies: the card and the tile fade.
    private func reach(_ goal: Goal) {
        guard let now = goals.goal(goal.id) else { return }
        let on = !now.reached
        let move = Motion.choose(.timingCurve(Tokens.Motion.turnCurve.x1, Tokens.Motion.turnCurve.y1, Tokens.Motion.turnCurve.x2,
                                              Tokens.Motion.turnCurve.y2, duration: Tokens.Motion.turn), reduceMotion: reduceMotion)
        if on {
            wash = Wash(id: now.id, on: true, reachedAt: TaskItem.timestamp())
            goals.update(now.id, GoalPatch(reached: true))
            reachedCount += 1
            Task {
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 1080))
                guard wash?.id == now.id else { return }
                handOver(now.id)
                withAnimation(move) {
                    flying = now.id
                    wash = nil
                }
                try? await Task.sleep(for: .milliseconds(Int(Tokens.Motion.turn * 1000) + 100))
                if flying == now.id { flying = nil }
            }
            return
        }
        // Back to the grid: a goal that was under Show all comes back just the same.
        withAnimation(move) {
            wash = Wash(id: now.id, on: false, reachedAt: now.reachedAt ?? TaskItem.timestamp())
            goals.update(now.id, GoalPatch(reached: false))
        }
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            show(now.id)
            try? await Task.sleep(for: .milliseconds(Int((Tokens.Motion.turn + 0.82) * 1000)))
            if wash?.id == now.id { wash = nil }
        }
    }

    /// The row (iPhone) keeps a card in its place when the one it shows first, or its last, goes: the next one, or the
    /// one before the last.
    private func handOver(_ id: String) {
        guard !wide, let at = items.firstIndex(where: { $0.id == id }), railAt == id || at == items.count - 1 else { return }
        let left = items.filter { $0.id != id }
        railAt = left.isEmpty ? nil : left[min(at, left.count - 1)].id
    }

    /// Deleted: the card (or the tile) drops out, and the rest close up behind it.
    private func drop(_ goal: Goal) {
        dropping = goal.id
        Task {
            // The way out is set on the card before it goes.
            try? await Task.sleep(for: .milliseconds(16))
            withAnimation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion)) {
                handOver(goal.id)
                goals.remove(goal.id)
            }
            if selected == goal.id { selected = nil }
            try? await Task.sleep(for: .milliseconds(600))
            if dropping == goal.id { dropping = nil }
        }
    }

    /// Asked for from elsewhere (a goal's name on a task, the Roadmap): that goal comes into view — one reached and under
    /// Show all brings every goal reached into view first.
    private func takeFocus() {
        guard goals.ready, let id = router.goalFocus, let goal = goals.goal(id) else { return }
        router.goalFocus = nil
        if isReached(goal), !onShelf.contains(where: { $0.id == id }) { allReached = true }
        Task {
            // Once the page (and the shelf, opened) is laid out.
            try? await Task.sleep(for: .milliseconds(80))
            show(id, anchor: .center)
        }
    }
}

// MARK: - Pressing

/// A card or a tile pressed: it gives a little.
private struct GoalCardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: Tokens.Motion.fast), value: configuration.isPressed)
    }
}

/// A card's weeks pressed: a soft tint behind them.
private struct GoalWeeksPress: ButtonStyle {
    let won: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous)
                    .fill(won ? Tokens.materialSoft.color : Color.surface3)
                    .opacity(configuration.isPressed ? 1 : 0)
            }
            .animation(.easeOut(duration: Tokens.Motion.fast), value: configuration.isPressed)
    }
}

// MARK: - A goal reached, from its card to its tile

/// The card of a goal and its tile are one thing in two places: as a goal is reached its card folds down into the tile on
/// the shelf, and as it is opened again the tile unfolds back into its card. Off with Reduce Motion (they fade).
private struct GoalFlight: ViewModifier {
    let id: String?
    let namespace: Namespace.ID
    let on: Bool

    func body(content: Content) -> some View {
        if let id, on {
            content.matchedGeometryEffect(id: id, in: namespace)
        } else {
            content
        }
    }
}

// MARK: - The sheet's way in

/// The card or the tile a goal opens from (iOS 18: the sheet grows out of it).
private struct GoalZoomSource: ViewModifier {
    let id: String
    let namespace: Namespace.ID

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.matchedTransitionSource(id: id, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
            }
        } else {
            content
        }
    }
}

private struct GoalZoomIn: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    /// Off for a new goal asked for from the bar: there is no card for it yet, and the sheet comes up as sheets do.
    let on: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *), on {
            content.navigationTransition(.zoom(sourceID: id, in: namespace))
        } else {
            content
        }
    }
}

/// iPad: a large sheet, the size of a page.
private struct GoalSheetSizing: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}
