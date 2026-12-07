import SwiftUI

/// Goals (`GoalsView.tsx`): as many as a person needs, each a card — the days left the large number, a bar a week — and
/// after the last one an empty card to write the next one on; a goal reached turns into the black material. iPad: the
/// cards lie spread out, the chosen one in front and upright, the others tilted and a little lower; a swipe or a tap on
/// a card behind brings it forward. iPhone (and wherever the spread would leave a finger too little of each card): the
/// cards side by side, one to a screen, starting on the middle one. The three latest goals reached stay among the cards
/// and earlier ones are a menu away. A card opens its goal in a sheet (`GoalSheet`).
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
    @Namespace private var zoom

    /// The card in front (iPad), or on screen (iPhone), by its key; nil: the middle one.
    @State private var front: String?
    @State private var opened: Opened?
    /// What happens once the sheet is gone: a goal reached or deleted, or the way to Tasks.
    @State private var afterClose: (() -> Void)?
    /// A goal being reached (ink rises through its card) or opened again (it drains).
    @State private var wash: Wash?
    /// An earlier reached goal asked back into the deck.
    @State private var pinned: String?
    @State private var hovered: String?
    @State private var dragFrom: Int?
    @State private var draggedAt = Date.distantPast
    @State private var width: CGFloat = 0
    @State private var ticks = 0
    @State private var reachedCount = 0

    /// How many reached goals stay in the deck (the latest); earlier ones are in the menu.
    private static let reachedShown = 3
    private static let wideEnough: CGFloat = 560
    /// The least of each card behind that the spread leaves to tap; closer than this, the cards go side by side.
    private static let fingerRoom: CGFloat = 44

    struct Opened: Identifiable {
        /// The card it was opened from.
        let id: String
        let goal: Goal?
        let toDone: Bool
    }

    struct Wash: Equatable {
        let id: String
        let on: Bool
        let reachedAt: String
    }

    struct Item: Identifiable, Equatable {
        let id: String
        let goal: Goal?
    }

    private var today: DayKey { clock.today }
    private var aiOffered: Bool { AIOffer.shared.usage?.features?.goals != false }

    // MARK: What there is

    /// While ink rises (or drains), the deck stays as it was; it makes room once the card is done.
    private func isReached(_ g: Goal) -> Bool { wash?.id == g.id ? !wash!.on : g.reached }

    private var reachedInOrder: [Goal] {
        goals.goals.filter(isReached).sorted { ($0.reachedAt ?? "") < ($1.reachedAt ?? "") }
    }

    /// The reached goals the deck keeps: the latest three, or an earlier one asked back in place of the oldest of them.
    private var kept: [Goal] {
        let reached = reachedInOrder
        let latest = Array(reached.suffix(Self.reachedShown))
        guard let pinned, !latest.contains(where: { $0.id == pinned }), let pin = reached.first(where: { $0.id == pinned }) else { return latest }
        return [pin] + latest.dropFirst()
    }

    /// The cards, in the order the goals were written down, and after the last one, always, the empty card for the next.
    /// The empty card is a fresh one after each goal made or deleted (it appears in its place rather than sliding there).
    private var items: [Item] {
        let kept = Set(kept.map(\.id))
        let list = goals.goals.filter { !isReached($0) || kept.contains($0.id) }.map { Item(id: $0.id, goal: $0) }
        return list + [Item(id: "new-\(goals.goals.count)", goal: nil)]
    }

    private var earlier: [Goal] {
        let kept = Set(kept.map(\.id))
        return reachedInOrder.filter { !kept.contains($0.id) }
    }

    private func index(of key: String?, in items: [Item]) -> Int {
        if let key, let i = items.firstIndex(where: { $0.id == key }) { return i }
        if let key, key.hasPrefix("new-"), let i = items.firstIndex(where: { $0.goal == nil }) { return i }
        return max(0, (items.count - 1) / 2)
    }

    private func model(_ item: Item, linked: [String: [TaskItem]]) -> GoalFaceModel {
        guard let g = item.goal else { return .empty(today: today) }
        let progress = GoalMath.goalProgress(g, steps: linked[g.id] ?? [], today: today)
        return GoalFaceModel(goal: g, progress: progress, today: today, aiOffered: aiOffered, won: g.reached && wash?.id != g.id)
    }

    /// The reached face the ink uncovers while `item` is being reached or opened again.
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
                let items = self.items
                let linked = Dictionary(grouping: tasks.tasks.values.filter { $0.goalId != nil }) { $0.goalId ?? "" }
                if narrow || (width > 0 && !Self.spreads(items.count, in: width)) { rail(items, linked: linked) } else { deck(items, linked: linked) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if goals.ready { keys } }
        .background(.surface)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .sheet(item: $opened, onDismiss: {
            let run = afterClose
            afterClose = nil
            run?()
        }) { o in
            GoalSheet(goal: o.goal, toDone: o.toDone) { end in ended(end) }
                .modifier(GoalZoomIn(id: o.id, namespace: zoom))
                .modifier(GoalSheetSizing())
        }
        .sensoryFeedback(.selection, trigger: ticks)
        .sensoryFeedback(.success, trigger: reachedCount)
        .onChange(of: router.goalFocus, initial: true) { _, _ in takeFocus() }
        .onChange(of: goals.ready) { _, _ in takeFocus() }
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
            Button("Try again") {
                Task { await goals.load(today: today, weekStart: prefs.weekStart, aiOffered: AIOffer.shared.usage?.features?.goals ?? true) }
            }
            .buttonStyle(OutlineButtonStyle())
            .padding(.top, 20)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 360)
        .padding(.horizontal, 24)
        .padding(.bottom, 80)
    }

    /// Under the cards: how goals work, before the first one; the earlier reached goals.
    @ViewBuilder
    private var below: some View {
        let earlier = self.earlier
        if goals.goals.isEmpty || !earlier.isEmpty {
            VStack(spacing: 4) {
                if goals.goals.isEmpty {
                    Text("As many goals as you need. Each one moves by small steps you tick off in Tasks.")
                        .type(Tokens.Typography.footnote)
                        .foregroundStyle(.ink3)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 340)
                }
                if !earlier.isEmpty {
                    Menu {
                        Section("Reached") {
                            ForEach(earlier.reversed()) { g in
                                Button(g.title.count > 34 ? "\(g.title.prefix(33))…" : g.title) { bringBack(g) }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text("\(earlier.count) more reached")
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .type(Tokens.Typography.caption, weight: .medium)
                        .foregroundStyle(.ink2)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("goals.earlier")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
    }

    /// A keyboard (`PageKeys`): ← → go through the cards, ↵ or Space opens the one in front, ↓ what was done with it, N a
    /// new goal. Not while a goal is open, something else covers the page or a field is being typed in.
    private var keys: some View {
        PageKeys(keys: [.left, .right, .enter, .space, .down, .new],
                 active: opened == nil && model.keyboard.onPage && !TypingWatch.shared.active) { key in
            let items = self.items
            let at = index(of: front, in: items)
            switch key {
            case .left: bring(at - 1, items)
            case .right: bring(at + 1, items)
            case .down: if items[at].goal != nil { open(items[at], toDone: true) }
            case .new: if let new = items.last { open(new) }
            default: open(items[at])
            }
        }
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    // MARK: iPad: the deck

    /// How far apart `n` cards lie spread over `width`: evenly around the middle, 184 at most.
    private static func step(_ n: Int, in width: CGFloat) -> CGFloat {
        n > 1 ? max(0, min(184, (width - 360) / CGFloat(n - 1))) : 0
    }

    /// The deck needs the width of a card and some, and a finger's room of every card behind the one in front.
    private static func spreads(_ n: Int, in width: CGFloat) -> Bool {
        width >= wideEnough && (n < 2 || step(n, in: width) >= fingerRoom)
    }

    private func deck(_ items: [Item], linked: [String: [TaskItem]]) -> some View {
        GeometryReader { g in
            let w = g.size.width
            let top = max(24, ((g.size.height - GoalCardSize.height) / 2 - 10).rounded())
            let at = index(of: front, in: items)
            ZStack(alignment: .top) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    deckCard(item, i: i, at: at, items: items, width: w, linked: linked)
                }
            }
            .frame(width: w, height: GoalCardSize.height, alignment: .top)
            .contentShape(Rectangle())
            .simultaneousGesture(drag(items, at: at))
            .animation(.easeOut(duration: 0.2), value: hovered)
            .padding(.top, top)
            .frame(width: w, height: g.size.height, alignment: .top)
            .overlay(alignment: .top) {
                below
                    .padding(.top, top + GoalCardSize.height + 44)
            }
        }
    }

    private func deckCard(_ item: Item, i: Int, at: Int, items: [Item], width: CGFloat, linked: [String: [TaskItem]]) -> some View {
        let n = items.count
        let off = i - at
        let isFront = off == 0
        // Spread evenly around the middle: the outer cards further out, tilted and a little lower — the tilt and the drop
        // growing no more past the third card out, so that many cards stay a fan.
        let k = CGFloat(i) - CGFloat(n - 1) / 2
        let out = min(abs(k), 3) * (k < 0 ? -1 : 1)
        let x = (k * Self.step(n, in: width)).rounded()
        let y = (18 + abs(out) * 8).rounded()
        let model = model(item, linked: linked)
        let washing = washed(model, item)
        return card(item, model: model, washing: washing, showsBig: isFront, pressable: isFront) {
            guard dragFrom == nil, Date.now.timeIntervalSince(draggedAt) > 0.3 else { return }
            if isFront { open(item) } else { bring(i, items) }
        } onWeeks: {
            guard dragFrom == nil, Date.now.timeIntervalSince(draggedAt) > 0.3 else { return }
            if isFront { open(item, toDone: true) } else { bring(i, items) }
        }
        .scaleEffect(isFront ? 1 : 0.9, anchor: .top)
        .rotationEffect(.degrees(isFront ? 0 : Double(out) * 3), anchor: .top)
        .offset(x: x, y: isFront ? 0 : y - (hovered == item.id ? 8 : 0))
        .zIndex(isFront ? 50 : 40 - Double(abs(off)) * 2 - (off > 0 ? 1 : 0))
        .onHover { inside in
            if inside { hovered = item.id } else if hovered == item.id { hovered = nil }
        }
    }

    /// A swipe moves the deck a card at a time (a flick, further).
    private func drag(_ items: [Item], at: Int) -> some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { v in
                if dragFrom == nil {
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    dragFrom = at
                }
                guard let from = dragFrom else { return }
                bring(from + Int((-v.translation.width / 90).rounded(.towardZero)), items)
            }
            .onEnded { v in
                guard let from = dragFrom else { return }
                bring(from + Int((-v.predictedEndTranslation.width / 90).rounded(.towardZero)), items)
                dragFrom = nil
                draggedAt = .now
            }
    }

    private func bring(_ i: Int, _ items: [Item]) {
        let i = min(items.count - 1, max(0, i))
        guard items.indices.contains(i), index(of: front, in: items) != i else { return }
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion)) { front = items[i].id }
        ticks += 1
    }

    // MARK: iPhone: the rail

    private func rail(_ items: [Item], linked: [String: [TaskItem]]) -> some View {
        let k = width > 0 ? min(1, (width - 56) / GoalCardSize.width) : 1
        let side = max(16, ((width - GoalCardSize.width * k) / 2).rounded())
        return ScrollView {
            VStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 14) {
                        ForEach(items) { item in
                            let model = model(item, linked: linked)
                            card(item, model: model, washing: washed(model, item), showsBig: true, pressable: true) {
                                open(item)
                            } onWeeks: {
                                open(item, toDone: true)
                            }
                            .scaleEffect(k, anchor: .topLeading)
                            .frame(width: GoalCardSize.width * k, height: GoalCardSize.height * k, alignment: .topLeading)
                            .id(item.id)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.top, 24)
                    .padding(.bottom, 28)
                }
                .contentMargins(.horizontal, side, for: .scrollContent)
                .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
                .scrollPosition(id: $front, anchor: .center)
                .scrollIndicators(.hidden)
                .scrollClipDisabled()
                below
                    .padding(.bottom, 24)
            }
        }
        .scrollBounceBehavior(.basedOnSize, axes: .vertical)
        .pageTopMargin()
        .onAppear {
            // The middle card first.
            if front == nil || !items.contains(where: { $0.id == front }) { front = items[index(of: front, in: items)].id }
        }
    }

    // MARK: A card

    /// A card that opens its goal, with its weeks over its foot opening what was done.
    private func card(_ item: Item, model: GoalFaceModel, washing: (Bool, GoalFaceModel)?, showsBig: Bool, pressable: Bool,
                      action: @escaping () -> Void, onWeeks: @escaping () -> Void) -> some View {
        let won = model.won
        return ZStack(alignment: .bottom) {
            Button(action: action) {
                GoalCard(model: model, showsBig: showsBig, chevron: item.goal != nil, wash: washing?.0, washed: washing?.1)
                    .modifier(GoalZoomSource(id: item.id, namespace: zoom))
            }
            .buttonStyle(GoalCardPress(enabled: pressable))
            if item.goal != nil {
                Button(action: onWeeks) {
                    Color.clear
                        .frame(height: 70)
                        .contentShape(Rectangle())
                }
                .buttonStyle(GoalWeeksPress(won: won))
                .padding(.leading, 18)
                .padding(.trailing, 16)
                .padding(.bottom, 19)
                .accessibilityHidden(true)
            }
        }
        .frame(width: GoalCardSize.width, height: GoalCardSize.height)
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
        .transition(item.goal == nil
            ? .asymmetric(insertion: .opacity.animation(.easeOut(duration: Tokens.Motion.move)), removal: .identity)
            : .asymmetric(insertion: .opacity.animation(.easeOut(duration: Tokens.Motion.move)),
                          removal: reduceMotion ? AnyTransition.opacity.animation(Motion.reduced)
                              : AnyTransition.opacity.combined(with: .offset(y: 16)).combined(with: .scale(scale: 0.95)).animation(Motion.in(0.3))))
    }

    // MARK: Opening and closing

    private func open(_ item: Item, toDone: Bool = false) {
        guard opened == nil, wash == nil else { return }
        if !narrow { front = item.id }
        opened = Opened(id: item.id, goal: item.goal, toDone: toDone && item.goal != nil)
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
            // A new goal's card is the one in front (on screen).
            if isNew { front = goal.id }
            close()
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

    /// Reached: ink rises through the card; then the deck makes room for an empty one. Opened again: the ink drains.
    private func reach(_ goal: Goal) {
        guard let now = goals.goal(goal.id) else { return }
        let on = !now.reached
        wash = Wash(id: now.id, on: on, reachedAt: now.reachedAt ?? TaskItem.timestamp())
        goals.update(now.id, GoalPatch(reached: on))
        if on { reachedCount += 1 }
        Task {
            try? await Task.sleep(for: .milliseconds(on ? 1080 : 820))
            guard wash?.id == now.id else { return }
            withAnimation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion)) { wash = nil }
        }
    }

    /// Deleted: the card drops out, the deck closes up behind it.
    private func drop(_ goal: Goal) {
        let i = items.firstIndex { $0.id == goal.id } ?? 0
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion)) {
            goals.remove(goal.id)
            let after = items
            if !after.isEmpty { front = after[min(i, after.count - 1)].id }
        }
    }

    /// An earlier reached goal, back in the deck, in front.
    private func bringBack(_ goal: Goal) {
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion)) {
            pinned = goal.id
            front = goal.id
        }
    }

    /// Asked for from elsewhere (a goal's name on a task, the Roadmap): that goal in front, an earlier reached one back in
    /// the deck for it.
    private func takeFocus() {
        guard goals.ready, let id = router.goalFocus else { return }
        router.goalFocus = nil
        guard goals.goal(id) != nil else { return }
        if !items.contains(where: { $0.id == id }) { pinned = id }
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.fold), reduceMotion: reduceMotion)) { front = id }
    }
}

// MARK: - Pressing

/// A card pressed: it gives a little (the card in front; the ones behind come forward instead).
private struct GoalCardPress: ButtonStyle {
    let enabled: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(enabled && configuration.isPressed ? 0.985 : 1)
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

// MARK: - The sheet's way in

/// The card a goal opens from (iOS 18: the sheet grows out of it).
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

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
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
