import SwiftUI

/// Goals (`GoalsView.tsx`): as many as a person needs, each a card — the days left the large number, a bar a week. The
/// goals in progress stand in the order they were written down: on iPad on one grid, every card upright, whole and the
/// same size (`GoalGrid`), as many to a row as fit; on iPhone (and in a window narrower than 560 points) in a row to
/// swipe, the first under the page's name and the next showing its edge. Under them, apart, on a shelf of the quieter
/// paper, the goals reached, the latest first: on iPad a tile each, one row of them and Show all for the rest; on iPhone
/// small squares side by side (`GoalSquare`), all of them. New goal is in the bar (and N); with nothing in progress an
/// empty card stands first. A card, a tile or a square opens its goal in a sheet (`GoalSheet`), which grows out of it.
struct GoalsScreen: View {
    let user: AppUser
    @Environment(GoalStore.self) private var goals
    @Environment(TaskStore.self) private var tasks
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(AppModel.self) private var model
    @Environment(Preferences.self) private var prefs
    @Environment(Toaster.self) private var toaster
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.pageTabsRoom) private var menu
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
    /// The card its square folds down from, and unfolds back into (`unfolding`: on its way there).
    @State private var folding: GoalSquare.Card?
    @State private var unfolding = false
    /// The card or the tile the keyboard is on (iPad with a keyboard): it lifts.
    @State private var selected: String?
    /// The card the row (iPhone) shows first.
    @State private var railAt: String?
    /// A card or a tile to bring into view.
    @State private var reveal: Reveal?
    @State private var width: CGFloat = 0
    /// How tall the page is under its name, the menu's row included (a keyboard over it doesn't count).
    @State private var height: CGFloat = 0
    /// iPhone: the shelf's paper is what the page shows at its foot.
    @State private var paper = true
    /// The last day of this goal has just been ticked: its card is as it was, all of them in ink, until it is reached.
    @State private var finishing: String?
    /// The goals are being read again ("Try again").
    @State private var trying = false
    /// The first goal, just written on the empty card: until its sheet is gone, its card is the one the sheet came from.
    @State private var born: (goal: String, from: String)?
    /// Where the cards and the squares stand in the window: a goal reached flies from one to the other.
    @State private var spots = Spots()
    /// The square the row on the shelf shows first.
    @State private var squareAt: String?

    /// (Not watched: they change with every frame a row is swiped.)
    private final class Spots {
        var cards: [String: CGRect] = [:], squares: [String: CGRect] = [:]
    }

    struct Opened: Identifiable {
        /// The card or the tile it was opened from ("new" for a new goal).
        let id: String
        let goal: Goal?
        let toDone: Bool
        /// It grows out of a card or a tile on the page (not a new goal asked for from the bar).
        let zooms: Bool
        /// What a new goal begins with.
        var draft: GoalDraft?
    }

    struct Wash: Equatable {
        let id: String
        /// Rising (being reached); false: draining (coming back).
        let on: Bool
        let reachedAt: String
        /// Begun with a tap on the card itself: there is no open goal to wait for.
        var atOnce = false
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
    /// A goal opened again, from its square to its card (seconds): as long as the way down.
    private static let unfolds = 0.76

    private var today: DayKey { clock.today }
    private var aiOffered: Bool { AIOffer.shared.usage?.features?.goals != false }
    private var wide: Bool { !narrow && width >= GoalGrid.wide }
    private var grid: GoalGrid.Grid { GoalGrid.grid(width) }

    // MARK: What there is

    /// While ink rises through its card, a goal reached stays on the grid; it goes to the shelf once the card is inked.
    /// (Once its card leaves for the shelf, `GoalMoment`.)
    private func isReached(_ g: Goal) -> Bool {
        g.reached && !(wash?.id == g.id && wash?.on == true) && !(router.moment?.id == g.id && router.moment?.leaves == false)
    }
    /// Its card is over the page just now, not on it.
    private func isAway(_ id: String) -> Bool { router.moment?.id == id }

    private var active: [Goal] { goals.goals.filter { !isReached($0) } }
    private var reached: [Goal] { goals.goals.filter(isReached).sorted(by: GoalMath.latestReached) }

    /// The goals in progress in the order they were written down; with none, the empty card for the next one.
    private var items: [Item] {
        let list = active.map { Item(id: $0.id, goal: $0) }
        return list.isEmpty ? [Item(id: Self.newKey, goal: nil)] : list
    }

    /// How many goals reached the shelf shows before Show all: a row of the grid's columns; on iPhone all of them.
    private var limit: Int { squares ? .max : grid.cols }
    /// On iPhone the goals reached are small squares under the cards, on the same page.
    private var squares: Bool { !wide }
    /// How tall a card is at full size. On a short iPhone so much lower that the goals reached stand whole under
    /// the cards; cut by the page's foot, their squares would fade into it.
    private var cardHeight: CGFloat {
        guard squares, height > 0, !reached.isEmpty else { return GoalCardSize.height }
        let under = 26 + 44 + GoalSquare.side(width, count: reached.count) + 32
        return min(GoalCardSize.height, max(306, (height - menu - under) / GoalGrid.railScale(width)))
    }
    /// The cards are lower than they would be, and everything stands a little closer.
    private var short: Bool { cardHeight < GoalCardSize.height }
    /// Every goal reached in view, not only the latest row of them.
    private var allReached: Bool { router.places.allReached }
    private var onShelf: [Goal] {
        let all = reached
        return allReached && all.count > limit ? all : Array(all.prefix(limit))
    }

    private func faceModel(_ goal: Goal?, linked: [String: [TaskItem]]) -> GoalFaceModel {
        guard let g = goal else { return .empty(today: today) }
        let progress = GoalMath.goalProgress(g, steps: linked[g.id] ?? [], today: today)
        var face = GoalFaceModel(goal: g, progress: progress, today: today, aiOffered: aiOffered, won: g.reached && wash?.id != g.id,
                                 run: g.reached ? nil : linked[g.id].flatMap { Run.current(of: $0) ?? (finishing == g.id ? Run.finished(of: $0) : nil) }.map { RunFace($0, today: today) })
        face.ringing = wash?.id == g.id && wash?.atOnce == true
        return face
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
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            let all = size.height + menu
            height = size.width == width ? max(height, all) : all
            width = size.width
        }
        .sheet(item: $opened, onDismiss: {
            born = nil
            let run = afterClose
            afterClose = nil
            run?()
        }) { o in
            GoalSheet(goal: o.goal, run: o.goal.flatMap { tasks.run(ofGoal: $0.id) }, begun: o.draft, toDone: o.toDone, road: squares) { end in ended(end) }
                .modifier(GoalZoomIn(id: o.id, namespace: zoom, on: o.zooms))
                .modifier(GoalSheetSizing())
        }
        .onChange(of: router.goalFocus, initial: true) { _, _ in takeFocus() }
        .onChange(of: goals.ready) { _, _ in takeFocus() }
        .onChange(of: router.newGoalRequest) { _, request in if request != nil, router.tab == .goals { newGoal() } }
        // A goal open: the app's plain keys stand aside (the goal's own are Esc and ⌘↵).
        .onChange(of: opened != nil) { _, open in if router.tab == .goals { router.goalOpen = open } }
        .onDisappear { router.goalOpen = false }
    }

    /// The goals couldn't be read and none are kept here yet.
    private func failed(_ error: GoalStore.LoadError) -> some View {
        let offline = error == .offline
        return VStack(spacing: 0) {
            Text(offline ? tr("You’re offline.") : tr("Couldn’t load your goals."))
                .type(Tokens.Typography.headline, weight: .semibold)
                .foregroundStyle(.ink)
            Text(offline ? tr("Your goals will show up when you’re back.") : tr("Something went wrong on our side. Try again in a moment."))
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .padding(.top, 4)
            Button(trying ? tr("Trying…") : tr("Try again")) {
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
                    if width > 0, first {
                        FirstGoal(today: today, size: CGSize(width: width, height: height - menu - (narrow ? 20 : 48)), zoom: zoom, own: Self.newKey) { begin($0) }
                            .transition(.identity)
                    } else if width > 0 {
                        Group {
                            if wide { gridOfCards(items, linked: linked) } else { row(items, linked: linked) }
                        }
                        // A card coming back from the shelf travels over its paper.
                        .zIndex(wash?.on == false ? 1 : 0)
                        if !reached.isEmpty {
                            if squares { rowOfSquares(reached, linked: linked) } else { shelf(reached, linked: linked) }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            .background { ListStart(list: .page(.goals)) }
            .pageTopMargin()
            .pageGround(paper && !reached.isEmpty ? .canvas : .surface)
            .background { keys(items) }
            .onChange(of: reveal) { _, r in
                guard let r else { return }
                withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { proxy.scrollTo(r.id, anchor: r.anchor) }
            }
        }
        // Show all and Show less: the rest of the tiles come and go.
        .animation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion), value: allReached)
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
        }
        .padding(EdgeInsets(top: GoalGrid.top, leading: GoalGrid.side, bottom: 24, trailing: GoalGrid.side))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("In progress"))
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
                // (Every page's cards begin on the same line.)
                .padding(.top, squares ? 8 : GoalGrid.top)
                .padding(.bottom, short ? 18 : 24)
            }
            .contentMargins(.horizontal, GoalGrid.side, for: .scrollContent)
            // A flick goes as far as it is thrown; wherever it stops, a card stands at the edge.
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollPosition(id: $railAt, anchor: .leading)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .background { ListStart(list: .cards) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(tr("In progress"))
            .accessibilityIdentifier("goals.row")
        }
    }

    // MARK: A card

    /// A card at `k` of its full size that opens its goal, with its weeks over its foot opening what was done.
    private func card(_ item: Item, k: CGFloat, linked: [String: [TaskItem]]) -> some View {
        let model = faceModel(item.goal, linked: linked)
        let washing = washed(model, item)
        // (Nothing drains, the square is the card by the time it stands in its place.)
        let inked = squares ? nil : washing
        let tall = cardHeight
        return ZStack(alignment: .bottom) {
            Button { open(item) } label: {
                GoalCard(model: model, chevron: item.goal != nil, lifted: selected == item.id, wash: inked?.0, washed: inked?.1,
                         drainAfter: wash?.atOnce == true ? 0 : Tokens.Motion.turn)
                    .modifier(GoalZoomSource(id: born?.goal == item.id ? born!.from : item.id, namespace: zoom))
            }
            .buttonStyle(GoalCardPress())
            if let goal = item.goal, let run = model.run {
                // Today's tick, right on the card.
                Button { tick(goal) } label: {
                    Color.clear
                        .frame(height: RunToday.height + 8)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(run.today == nil)
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
                .accessibilityHidden(true)
            } else if item.goal != nil {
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
        .frame(width: GoalCardSize.width, height: tall)
        .environment(\.goalCardHeight, tall)
        .opacity(isAway(item.id) ? 0 : 1)
        .overlay(alignment: .topLeading) {
            // The ring at the card's head: the whole goal, or only what was done for it today? People take it for either, so it asks.
            // (A goal with a tick a day has its tick at the foot.)
            if let goal = item.goal, wash == nil, model.run == nil {
                Menu {
                    Button(tr("Done for today"), systemImage: "checkmark.circle") { didToday(goal) }
                    Button(tr("Goal reached"), systemImage: Icon.goals) { reached(from: goal) }
                } label: {
                    Color.clear.frame(width: 52, height: 52).contentShape(Circle())
                }
                .menuOrder(.fixed)
                .menuIndicator(.hidden)
                .buttonStyle(GoalRingPress())
                .offset(x: GoalRing.center.x - 26, y: GoalRing.center.y - 26)
                .accessibilityHidden(true)
            }
        }
        .scaleEffect(k, anchor: .topLeading)
        .frame(width: GoalCardSize.width * k, height: tall * k, alignment: .topLeading)
        // Coming back from its tile, the card unfolds from the tile's height: it is cut to the box it flies in.
        .frame(minWidth: 0, idealWidth: GoalCardSize.width * k, maxWidth: GoalCardSize.width * k,
               minHeight: 0, idealHeight: tall * k, maxHeight: tall * k, alignment: .topLeading)
        .overlay {
            if unfolding, returning(item.id), let folding, let won = washing?.1 {
                let side = GoalSquare.side(width, count: reached.count + 1)
                GoalSquare(model: won, side: side, from: folding)
                    // It is graphite on its way, and paper as it settles.
                    .visualEffect { square, now in
                        square.opacity(SkyMath.smooth(0, 0.045, (folding.width - now.size.width) / max(1, folding.width - side)))
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: returning(item.id) ? Tokens.Radius.card * k : 0, style: .continuous).inset(by: returning(item.id) ? 0 : -60))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spots.cards[item.id] = $0 }
        .modifier(GoalFlight(id: item.goal?.id, namespace: fly, on: !reduceMotion))
        .modifier(GoalDrop(on: squares && dropping == item.id))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.goal?.title ?? tr("New goal"))
        .accessibilityValue(item.goal == nil ? "" : model.spoken(today: today))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(item) }
        .accessibilityActions {
            if let goal = item.goal {
                if let run = model.run {
                    if let today = run.today { Button(today ? tr("Open today again") : tr("Done for today")) { tick(goal) } }
                } else {
                    Button(tr("What was done")) { open(item, toDone: true) }
                    Button(tr("Done for today")) { didToday(goal) }
                }
                Button(tr("Mark as reached")) { reached(from: goal) }
            }
        }
        .accessibilityIdentifier(item.goal == nil ? "goals.new" : "goals.card")
        .id(item.id)
        .zIndex(wash?.id == item.id ? 1 : 0)
        .transition(dropping == item.id && !reduceMotion
            ? .asymmetric(insertion: .opacity, removal: .opacity.combined(with: .offset(y: 16)).combined(with: .scale(scale: 0.95)))
            // A card coming back from its tile is the tile unfolding; a card that went to the shelf gives way to its tile.
            : .asymmetric(insertion: returning(item.id) && !reduceMotion ? .identity : .opacity,
                          // (It leaves for its square, which is there in its place, just as large, and folds
                          // down. One deleted has gone by then: `GoalDrop`.)
                          removal: squares && !reduceMotion ? .identity
                              : .opacity.animation(.easeOut(duration: reduceMotion ? Tokens.Motion.reduced : Tokens.Motion.fast))))
    }

    // MARK: The shelf

    /// The goals reached, apart from the ones in progress: on the quieter paper, which runs on to the foot of the page.
    private func shelf(_ reached: [Goal], linked: [String: [TaskItem]]) -> some View {
        let shown = onShelf
        let more = reached.count > limit
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                HStack(spacing: 7) {
                    Text(tr("Reached|goals"))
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
                        router.places.allReached.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text(allReached ? tr("Show less") : tr("Show all"))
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
        .background(alignment: .top) { shelfPaper }
        .onGeometryChange(for: Bool.self) { g in g.bounds(of: .scrollView(axis: .vertical)).map { $0.maxY > 60 } ?? true } action: { paper = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("goals.shelf")
    }

    /// The goals reached in one row of small squares, the latest first. As many as there are, the page stays as
    /// high as it is: more than three are swiped through.
    private func rowOfSquares(_ reached: [Goal], linked: [String: [TaskItem]]) -> some View {
        let side = GoalSquare.side(width, count: reached.count)
        return VStack(alignment: .leading, spacing: 12) {
            PartName(name: tr("Reached|goals"), note: GoalWords.number(reached.count))
                .padding(.horizontal, TaskCard.mark)
            ScrollView(.horizontal) {
                HStack(spacing: GoalSquare.gap) {
                    ForEach(reached) { goal in tile(goal, k: 1, linked: linked, side: side) }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, GoalGrid.side, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .never))
            .scrollPosition(id: $squareAt, anchor: .leading)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
        .padding(.top, short ? 14 : 18)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) { shelfPaper }
        .onGeometryChange(for: Bool.self) { g in g.bounds(of: .scrollView(axis: .vertical)).map { $0.maxY > 60 } ?? true } action: { paper = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("goals.shelf")
    }

    /// The shelf's paper goes on under the page's foot (and under a pull past it).
    private var shelfPaper: some View {
        Color.canvas
            .frame(height: 6000)
            .hairline(.top)
            .accessibilityHidden(true)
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

    /// `side`: a square so large in place of the tile.
    private func tile(_ goal: Goal, k: CGFloat, linked: [String: [TaskItem]], side: CGFloat? = nil) -> some View {
        let model = faceModel(goal, linked: linked)
        let item = Item(id: goal.id, goal: goal)
        return Button { open(item) } label: {
            Group {
                if let side {
                    GoalSquare(model: model, side: side, lifted: selected == goal.id, from: flying == goal.id && !reduceMotion ? folding : nil)
                } else {
                    GoalTile(model: model, k: k, lifted: selected == goal.id)
                }
            }
            .modifier(GoalZoomSource(id: goal.id, namespace: zoom, radius: side == nil ? Tokens.Radius.card : GoalSquare.radius))
        }
        .buttonStyle(GoalCardPress())
        .modifier(GoalFlight(id: goal.id, namespace: fly, on: !reduceMotion))
        // (Its place on the shelf, however large the square still is.)
        .frame(width: side, height: side)
        .opacity(isAway(goal.id) ? 0 : 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { spots.squares[goal.id] = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(goal.title)
        .accessibilityValue(model.spoken(today: today))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { open(item) }
        .accessibilityIdentifier("goals.tile")
        .id(goal.id)
        // On its way down it passes over the others while they make room.
        .zIndex(flying == goal.id ? 1 : 0)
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
        guard opened == nil, wash == nil, router.moment == nil else { return }
        if !keepSelection { selected = nil }
        opened = Opened(id: item.id, goal: item.goal, toDone: toDone && item.goal != nil, zooms: true)
    }

    /// New goal (the bar's button, N): from the empty card when it stands on the page; otherwise the sheet comes up on its
    /// own, and the new card is shown once it is kept.
    private func newGoal() {
        guard goals.ready, opened == nil, wash == nil else { return }
        if first { return begin(nil) }
        if let empty = items.first(where: { $0.goal == nil }) { return open(empty) }
        selected = nil
        opened = Opened(id: Self.newKey, goal: nil, toDone: false, zooms: false)
    }

    /// No goal has been written yet (`FirstGoal`).
    private var first: Bool { goals.goals.isEmpty }

    /// The first one, from what is offered or from nothing.
    private func begin(_ start: FirstGoal.Start?) {
        guard opened == nil else { return }
        opened = Opened(id: start?.id ?? Self.newKey, goal: nil, toDone: false, zooms: true, draft: start?.draft(today: today))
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
            if isNew, let opened, opened.zooms { born = (goal.id, opened.id) }
            close {
                guard isNew else { return }
                show(goal.id)
                if tasks.run(ofGoal: goal.id) != nil { model.offer(.evening) }
            }
        case .reach(let goal):
            finishing = goal.id
            Task {
                try? await Task.sleep(for: .seconds(2))
                finishing = nil
            }
            // (The card takes over as the sheet has folded down onto it, not once iOS is done with the sheet.)
            guard squares, !reduceMotion, !goal.reached else { return close { reach(goal) } }
            close()
            Task {
                try? await Task.sleep(for: .milliseconds(260))
                reach(goal)
            }
        case .delete(let goal):
            close { drop(goal) }
        case .openTasks:
            close {
                router.goToToday(today)
                router.show(.day, today: today)
            }
        case .openRoad(let goal):
            close { router.openRoad(at: goal.id) }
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
    private func reach(_ goal: Goal, atOnce: Bool = false) {
        guard let now = goals.goal(goal.id) else { return }
        let on = !now.reached
        if on, squares, !reduceMotion, let from = spots.cards[now.id] { return celebrate(now, from: from, undo: atOnce) }
        let move = Motion.choose(.timingCurve(Tokens.Motion.turnCurve.x1, Tokens.Motion.turnCurve.y1, Tokens.Motion.turnCurve.x2,
                                              Tokens.Motion.turnCurve.y2, duration: Tokens.Motion.turn), reduceMotion: reduceMotion)
        if on {
            wash = Wash(id: now.id, on: true, reachedAt: TaskItem.timestamp(), atOnce: atOnce)
            goals.update(now.id, GoalPatch(reached: true))
            Haptics.success()
            Task {
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 150 : atOnce ? 820 : 1080))
                guard wash?.id == now.id else { return }
                handOver(now.id)
                folding = cardNow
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
        folding = cardNow
        unfolding = squares && !reduceMotion
        let long = unfolding ? Self.unfolds : Tokens.Motion.turn
        withAnimation(unfolding ? .timingCurve(0.42, 0, 0.18, 1, duration: long) : move) {
            wash = Wash(id: now.id, on: false, reachedAt: now.reachedAt ?? TaskItem.timestamp())
            goals.update(now.id, GoalPatch(reached: false))
        }
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            show(now.id)
            try? await Task.sleep(for: .milliseconds(Int(long * 1000) - (squares ? 20 : 80)))
            unfolding = false
            // (The ink drains.)
            if !squares { try? await Task.sleep(for: .milliseconds(900)) }
            if wash?.id == now.id { wash = nil }
        }
    }

    /// The goal's card has the screen to itself for a moment, and then lands on the shelf (`GoalMoment`).
    private func celebrate(_ goal: Goal, from: CGRect, undo: Bool) {
        guard router.moment == nil else { return }
        let moment = GoalMoment(goal, steps: tasks.tasks.values.filter { $0.goalId == goal.id }, today: today, aiOffered: aiOffered,
                                from: from, tall: cardHeight, side: GoalSquare.side(width, count: reached.count + 1))
        var still = Transaction()
        still.disablesAnimations = true
        moment.onHome = { [weak moment] in
            // The page makes room for it, out of sight.
            withTransaction(still) {
                handOver(goal.id)
                squareAt = goal.id
            }
            Task {
                await NextFrame.drawn()
                try? await Task.sleep(for: .milliseconds(30))
                moment?.land(at: spots.squares[goal.id])
            }
        }
        moment.onDone = {
            withTransaction(still) { router.moment = nil }
            GoalMomentWindow.hide()
            guard undo else { return }
            toaster.show(tr("Goal reached"), action: tr("Undo")) { [goals] in
                guard goals.goal(goal.id)?.reached == true else { return }
                reach(goal)
            }
        }
        GoalMomentWindow.show(moment, clock: clock)
        withTransaction(still) {
            router.moment = moment
            goals.update(goal.id, GoalPatch(reached: true))
        }
        AccessibilityNotification.Announcement(tr("Goal reached: {title}", ["title": goal.title])).post()
    }

    /// Today's tick on the card itself. With the last of them the goal is reached.
    private func tick(_ goal: Goal) {
        guard opened == nil, wash == nil, router.moment == nil, let run = tasks.run(ofGoal: goal.id) else { return }
        let on = run.doneOn(today) == nil
        Haptics.ticked(on)
        if on, run.open.count == 1 { finishing = goal.id }
        guard tasks.tick(run, on, today: today) else { return }
        Task {
            // (The circle fills first.)
            try? await Task.sleep(for: .milliseconds(560))
            reached(from: goal)
            finishing = nil
        }
    }

    /// Something was done for it today, without a step planned: it is a step done, and its week grows by it.
    private func didToday(_ goal: Goal) {
        let step = tasks.create(title: goal.title, date: today, done: true, goalId: goal.id)
        Haptics.done()
        let undo = tasks.rememberAdded([step.id])
        toaster.show(tr("Counted for today"), action: tr("Undo")) { [tasks] in tasks.undo(undo) }
    }

    /// A card as it stands on the page now.
    private var cardNow: GoalSquare.Card {
        GoalSquare.Card(width: GoalCardSize.width * GoalGrid.railScale(width), tall: cardHeight)
    }

    /// Reached with the ring on its card: a tap goes astray more easily than the button in an open goal, so it can be undone.
    private func reached(from goal: Goal) {
        guard opened == nil, wash == nil, router.moment == nil else { return }
        reach(goal, atOnce: true)
        // (It says so itself, once its card has landed.)
        if router.moment != nil { return }
        toaster.show(tr("Goal reached"), action: tr("Undo")) { [goals] in
            guard goals.goal(goal.id)?.reached == true else { return }
            wash = nil
            reach(goal)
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
        let drops = squares && items.contains { $0.id == goal.id }
        withAnimation(drops ? .easeOut(duration: reduceMotion ? Tokens.Motion.reduced : Tokens.Motion.fast) : nil) { dropping = goal.id }
        Task {
            // The way out is set on the card before it goes. (It has gone before the row closes up.)
            try? await Task.sleep(for: .milliseconds(drops ? 150 : 16))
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
        if isReached(goal), !onShelf.contains(where: { $0.id == id }) { router.places.allReached = true }
        Task {
            // Once the page (and the shelf, opened) is laid out.
            try? await Task.sleep(for: .milliseconds(80))
            show(id, anchor: .center)
        }
    }
}

// MARK: - Pressing

/// A card or a tile pressed: it gives a little.
struct GoalCardPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: Tokens.Motion.fast), value: configuration.isPressed)
    }
}

/// The ring pressed: a soft tint around it.
private struct GoalRingPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background { Circle().fill(.ink.opacity(configuration.isPressed ? 0.07 : 0)).padding(6) }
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

/// A goal deleted. Its card sinks out of the row, still in its place there. (Not as a transition: which one a
/// view leaves by is settled when it comes, and a card leaves for its square.)
private struct GoalDrop: ViewModifier {
    let on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let moves = on && !reduceMotion
        content
            .scaleEffect(moves ? 0.95 : 1)
            .offset(y: moves ? 16 : 0)
            .opacity(on ? 0 : 1)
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
struct GoalZoomSource: ViewModifier {
    let id: String
    let namespace: Namespace.ID
    var radius = Tokens.Radius.card

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.matchedTransitionSource(id: id, in: namespace) { source in
                source.clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            }
        } else {
            content
        }
    }
}

struct GoalZoomIn: ViewModifier {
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
struct GoalSheetSizing: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}
