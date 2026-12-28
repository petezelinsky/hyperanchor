import SwiftUI

/// The Agent among the pages. The agent itself in the middle of it, and the one thing it sees in the person's days. That is all.
/// What could be asked of it stands ready over the field at the page's foot, first what it would do about that very thing, and
/// anything at all is written or spoken there. Once something is asked the agent goes up, and what it would do stands under it,
/// dashed as everything is that is only suggested: a tap leaves one of them out, and at the foot they are added, or not. Added,
/// they are the same tasks as on Tasks, to be ticked, opened and moved there and then. Someone who has nothing yet taps what
/// matters to them, and the field has it in words, ready to be sent.
struct AgentPage: View {
    let user: AppUser
    @Environment(TaskStore.self) private var store
    @Environment(GoalStore.self) private var goals
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.narrowWindow) private var narrow
    @Environment(Planner.self) private var agent
    @Environment(\.scenePhase) private var scene
    /// What someone new wants in their week, in the order it was tapped.
    @State private var topics: [AgentTopic] = []
    /// The rule being written (a wish that waits in the field stays there).
    @State private var rule = ""
    /// The page over its foot, as large as it is now.
    @State private var size = CGSize.zero
    @State private var editor = ListEditor()
    /// What it noticed was said yes to a moment ago, and is being done.
    @State private var taking: String?
    /// The last thing it noticed: it is still there as it goes.
    @State private var last: Finding?
    @FocusState private var focus: TaskField?
    @FocusState private var writing: Bool

    var body: some View {
        let wish = (agent.showsRules ? rule : agent.draft).trimmingCharacters(in: .whitespacesAndNewlines), reply = reply
        let page = page(reply, clock.today), rows = rows(page, reply)
        List {
            ForEach(rows) { row in
                switch row {
                case .top: top(page, reply, alone: rows.count == 1)
                case .rule(let rule): AgentRule(rule: rule) { animated(settle) { agent.forget(rule) } }
                case .day(let day): AgentDayName(day: day, today: clock.today)
                case .card(let offer, let task):
                    AgentCard(offered: offer != nil) {
                        if let task {
                            EditableTaskRow(task: task, editor: editor, focus: $focus,
                                            actions: TaskActions(store: store, toaster: toaster, today: clock.today))
                        }
                    } offer: {
                        if let offer {
                            AgentOfferRow(offer: offer, goal: goals.goal(offer.goalId), today: clock.today) { toggle(offer) }
                        }
                    }
                    .cardRow(wide: !narrow)
                }
            }
        }
        .listStyle(.plain)
        .environment(\.wakesSoon, isNew != true)
        .environment(\.defaultMinListRowHeight, 0)
        .scrollContentBackground(.hidden)
        .background { ListStart(list: .page(.agent)) }
        .background {
            TapBeside {
                (focus, writing) = (nil, false)
                router.stopTypingPart()
                router.selectedTask = nil
            }
        }
        .background(.surface)
        // (iPad: Day's column in the middle.)
        .contentMargins(.horizontal, side, for: .scrollContent)
        .pageTopMargin(Self.over)
        .contentMargins(.bottom, Self.under, for: .scrollContent)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .onRoom { now, moves in withAnimation(moves ? settle : nil) { size = now } }
        .bottomBar(away: editor.editing != nil || router.writingPart != nil || router.typingPart != nil) { bar(wish, page, reply) }
        .animation(settle, value: writing)
        .onChange(of: focus) { old, new in editor.focusChanged(from: old, to: new, store: store, focus: $focus) }
        // (Done, with a rule still in the field: it is meant.)
        .onChange(of: agent.showsRules) { _, open in if !open { keep(rule.trimmingCharacters(in: .whitespacesAndNewlines)) } }
        // (Asked before the AI was allowed, it begins once it is.)
        .onChange(of: agent.working) { _, works in if works { topics = [] } }
        .task(id: clock.today) { await start() }
        // What it notices follows the tasks and the goals, while it stands there with nothing asked of it.
        .task(id: Notices(tasks: store.tasks.count, open: store.tasks(on: clock.today).count { !$0.done }, goals: goals.goals, day: clock.today, scene: scene, rests: agent.run == nil && !agent.working)) {
            guard scene == .active, agent.run == nil, !agent.working, taking == nil else { return }
            agent.notice()
        }
        .task(id: Asks(scene: scene, day: clock.today, spent: agent.spent)) { await ask() }
        // (Come back to later, it is ready for something new.)
        .onDisappear {
            editor.reset(store: store, focus: $focus)
            router.selectedTask = nil
            agent.settle()
            rule = ""
            agent.showsRules = false
            topics = []
        }
    }

    /// The air over what is on the page, and under it.
    private static let over: CGFloat = 8, under: CGFloat = 24

    /// iPad: from the page's edges to Day's column in the middle.
    private var side: CGFloat { narrow ? 0 : max(24, (size.width - DayScreen.column) / 2) }

    private var reply: AgentReply? {
        guard !agent.working else { return nil }
        let run = agent.run
        return AgentReply(run, offers: agent.offers, trouble: agent.trouble, stopped: agent.stopped, before: agent.runs.filter { $0.id != run?.id }, store: store, today: clock.today)
    }

    private func start() async {
        let today = clock.today
        await store.load(today...today.adding(days: 13))
        await store.loadEarlier(before: today)
        // (What it notices is in what was.)
        await store.learn(today.adding(days: -150)...today.adding(days: 30))
    }

    // MARK: The agent

    private func top(_ page: Page, _ reply: AgentReply?, alone: Bool) -> some View {
        AgentTop(now: .init(words: .init(lead: page.lead, says: page.title.ended, asks: page.asks, note: page.note), under: page.topics || page.finding != nil, face: face(page, alone: alone), alone: alone),
                 look: look(page, reply), room: size.height - Self.over - Self.under, holds: page.finding == nil ? nil : 4) {
            if let finding = page.finding ?? (page.topics ? nil : last) {
                FindingStage(finding: finding, taken: taking == finding.id, today: clock.today, goal: { goals.goal($0) }, toggle: { toggle($0, of: finding) },
                             take: { take(finding) }, leave: { leave(finding) }, height: size.height < 480 ? 122 : 156)
            } else if page.topics {
                AgentTopics(all: offeredTopics, on: topics) { tap($0) }
            }
        }
        .onChange(of: page.finding, initial: true) { _, now in if let now { last = now } }
        .listRowInsets(EdgeInsets())
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// As large as there is room for: on a small phone, and where the keyboard has taken the room, it is smaller; and so it is
    /// over what it has written.
    private func face(_ page: Page, alone: Bool) -> CGFloat {
        if size.height < 340 { return 48 }
        if !alone { return 56 }
        if page.finding != nil { return size.height > 560 ? 64 : 48 }
        return page.topics ? size.height > 600 ? 80 : 56 : size.height > 520 ? 88 : 72
    }

    /// Where the agent looks: along the days as it reads them; at what it writes, at the line while they write; glad once something
    /// is there.
    private func look(_ page: Page, _ reply: AgentReply?) -> AgentLooks.Look {
        if agent.working { return agent.doing?.day == nil ? .reads : .down }
        if writing { return .field }
        if taking != nil { return .glad }
        if page.topics || page.finding != nil { return .down }
        return reply?.kind == .asks ? .asks : page.there ? .glad : .around
    }

    // MARK: What it says

    struct Page {
        /// Said before it, in gray: whom it speaks to.
        var lead = ""
        var title: String
        /// The question after it, in gray, that is answered on the page.
        var asks = ""
        var note = ""
        /// What it has noticed by itself, and would do.
        var finding: Finding?
        /// What could be said, over the field; `leads`: first of all what it would do about what it says.
        var offers: [AgentReply.Next] = []
        var leads = false
        var rules: [String] = []
        /// What a first week can be made of is under it.
        var topics = false
        /// What it speaks of is there already.
        var there = false
    }

    private func page(_ reply: AgentReply?, _ today: DayKey) -> Page {
        if let doing = agent.doing {
            return Page(title: doing.day.map { tr("Planning {day}|agent", ["day": Dates.relative($0, today: today)?.lowercased() ?? Dates.dayTo($0)]) }
                            ?? (doing.moves ? tr("Finding better days") : tr("Reading your days")))
        }
        if agent.showsRules {
            let some = [tr("No calls before ten"), tr("Keep Sundays free"), tr("Never more than five a day")].filter { !agent.rules.contains($0) }.map { AgentReply.Next($0) }
            return Page(title: agent.rules.isEmpty ? tr("What should I keep to?") : tr("Every plan keeps to this"), offers: some, rules: agent.rules)
        }
        if let reply {
            // (Claude didn't answer, and it was nothing the phone knows how to do: here is what it does.)
            let alone = agent.offers.isEmpty && agent.trouble.map { !$0.halfway && [.failed, .tooLong].contains($0.failure) } == true
            return Page(title: reply.title, note: reply.note, offers: reply.next + (alone ? Array(usual(today).prefix(2)) : []), rules: reply.kind == .noted && !writing ? agent.rules : [],
                        there: ![.asks, .stuck].contains(reply.kind))
        }
        if let trouble = agent.spent ? AIFailure.limit : agent.about?.ready == false ? .notConfigured : nil {
            let said = AgentReply.trouble(trouble)
            return Page(title: said.title, note: said.note)
        }
        if isNew == true {
            let lead = name.map { tr("I’m your agent, {name}.", ["name": $0]) } ?? tr("I’m your agent.")
            guard !writing else { return Page(lead: lead, title: tr("Let’s plan your week")) }
            return Page(lead: lead, title: tr("Let’s plan your week"), note: tr("Tap what should be in it."), topics: true)
        }
        // (While they write it only asks, and listens.)
        guard isNew == false, !writing else { return Page(lead: greeting, title: tr("What shall we plan?")) }
        if let finding = agent.findings.first { return Page(title: finding.says, asks: finding.asks, finding: finding) }
        // (It is looking: that takes a moment.)
        guard agent.noticed else { return Page(title: "") }
        // Nothing else is worth a word. What could be asked of it stands ready, first of all to look deeper than the phone can by itself.
        let deeper = AgentReply.Next(tr("What am I missing?"), tr("Look at everything I do and at my goals. What matters most to change now? Put it on the next days."), deep: true)
        return Page(lead: greeting, title: tr("All good for now"), offers: [deeper] + usual(today).prefix(2), leads: true)
    }

    /// With fewer tasks than this there is too little to speak of.
    static let little = 15

    /// Someone who has never planned with it, and has next to nothing for it to go by. nil: that isn't known yet.
    private var isNew: Bool? {
        if agent.met || store.tasks.count >= Self.little { return false }
        return (agent.about?.tasks).map { $0 < Self.little } ?? (FirstSteps.shared.on ? true : nil)
    }

    private var name: String? { user.name.split(separator: " ").first.map(String.init) }

    private var greeting: String {
        let hour = clock.hour
        if hour < 5 || hour >= AgentLimits.evening { return name.map { tr("Good evening, {name}.", ["name": $0]) } ?? tr("Good evening.") }
        if hour < 12 { return name.map { tr("Good morning, {name}.", ["name": $0]) } ?? tr("Good morning.") }
        return name.map { tr("Good afternoon, {name}.", ["name": $0]) } ?? tr("Good afternoon.")
    }

    /// What it can always do.
    private func usual(_ today: DayKey) -> [AgentReply.Next] {
        let ahead = Dictionary(grouping: store.tasks.values.filter { !$0.done && $0.date >= today && $0.goalId != nil }) { $0.goalId! }
        // (One that is ticked every day has no steps to add.)
        let goal = goals.goals.filter { !$0.reached && store.run(ofGoal: $0.id) == nil }.min { (ahead[$0.id]?.count ?? 0) < (ahead[$1.id]?.count ?? 0) }
        let saturday = today.adding(days: (6 - today.dayOfWeek + 7) % 7)
        return [.init(tr("Plan tomorrow"), own: .plan([today.adding(days: 1)]))] + (goal.map { [.init(tr("A step for a goal"), step($0), own: .step($0.id))] } ?? [])
            + (open(today) > 2 ? [.init(tr("A lighter today"), tr("Make today lighter"), own: .lighter(today))] : [])
            + [.init(tr("Plan the weekend"), own: .plan(today.dayOfWeek == 0 ? [today] : [saturday, saturday.adding(days: 1)]))]
    }

    private func open(_ day: DayKey) -> Int { store.tasks(on: day).count { !$0.done } }
    private func step(_ goal: Goal) -> String { tr("Add the next step for “{title}”", ["title": goal.title]) }

    // MARK: The first week

    /// What a week can be made of: their goals first.
    private var offeredTopics: [AgentTopic] {
        goals.goals.filter { !$0.reached && $0.title.count <= 24 }.prefix(2).map { AgentTopic.step(towards: $0.title) } + AgentTopic.all
    }

    private func tap(_ topic: AgentTopic) {
        Haptics.select()
        writing = false
        animated(settle) {
            if topics.contains(topic) { topics.removeAll { $0 == topic } } else { topics.append(topic) }
        }
    }

    // MARK: The lines

    private enum Row: Identifiable {
        /// What is offered on it, or the task that is there.
        case top, rule(String), day(DayKey), card(AgentOffer?, TaskItem?)

        var id: String {
            switch self {
            case .top: "top"
            case .rule(let rule): "rule-\(rule)"
            case .day(let day): "day-\(day.ordinal)"
            case .card(let offer, let task): offer?.id ?? task?.id ?? ""
            }
        }
    }

    /// The day a question was about: the page shows what is there.
    private func asked(_ reply: AgentReply?) -> DayKey? {
        guard reply?.kind == .told, let run = agent.run, run.steps.isEmpty else { return nil }
        return agent.meant(run.words)
    }

    /// Those of several days stand under the days' names, as in Week; and so does what is for another day than the one spoken of.
    private func rows(_ page: Page, _ reply: AgentReply?) -> [Row] {
        var rows: [Row] = [.top] + page.rules.map(Row.rule)
        guard !agent.showsRules else { return rows }
        let run = agent.run, offers = agent.offers, asked = offers.isEmpty ? asked(reply) : nil
        let tasks = (asked.map { store.tasks(on: $0).filter { !$0.done } } ?? agent.shown.compactMap(store.task)).filter { task in !offers.contains { $0.id == task.id } }
        let days = Set(tasks.map(\.date) + offers.map(\.day)).sorted()
        let named = if days.count > 1 || (agent.doing?.coming.count ?? 0) > 1 { true }
            else if let doing = agent.doing { doing.day.map { [$0] != days } ?? doing.moves }
            else { days.first != nil && (offers.isEmpty ? asked.map { [$0] } ?? run?.days ?? days : reply?.day.map { [$0] } ?? []) != days }
        for day in days {
            if named { rows.append(.day(day)) }
            rows += tasks.filter { $0.date == day }.map { .card(nil, $0) } + offers.filter { $0.day == day }.map { .card($0, nil) }
        }
        return rows
    }

    // MARK: The foot

    @ViewBuilder
    private func bar(_ wish: String, _ page: Page, _ reply: AgentReply?) -> some View {
        @Bindable var agent = agent
        // (With the keyboard up there are the words, and nothing else.)
        let decides = !agent.offers.isEmpty && !agent.working && !agent.showsRules, ready = decides || !page.offers.isEmpty || agent.canUndo
        VStack(spacing: 0) {
            if !writing {
                // (They have their room all the while: the agent doesn't move as they come and go.)
                ZStack {
                    if ready {
                        AgentNext(next: page.offers, leads: page.leads, undo: agent.canUndo ? { undo() } : nil,
                                  choice: decides ? .init(word: AgentReply.word(agent.offers, today: clock.today), can: agent.offers.contains(where: \.on), add: add, decline: decline) : nil) { take($0, reply) }
                            .modifier(AgentHead.ComesIn(page: .agent, after: 0.7))
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            AgentField(words: agent.showsRules ? $rule : $agent.draft, writing: $writing, hint: hint(reply), said: !topics.isEmpty,
                       ready: agent.showsRules ? !wish.isEmpty : !agent.spent && !(wish.isEmpty && topics.isEmpty), stop: agent.working ? { stop() } : nil) { send(wish) }
        }
        // (The field has the phone's 16 points of its own.)
        .padding(.horizontal, narrow ? 0 : side - 16)
        .padding(.bottom, narrow ? 0 : 8)
        // (A message stands over the line, and over what can be said next.)
        .toastInset(AgentField.height + 16 + 8 + (ready && !writing ? 44 : 0))
        .animation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion), value: ready)
        .background {
            VStack(spacing: 0) {
                LinearGradient(colors: [Color.surface.opacity(0), .surface], startPoint: .top, endPoint: .bottom).frame(height: 24)
                Color.surface
            }
            .padding(.top, -16)
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        }
    }

    /// What the field asks for.
    private func hint(_ reply: AgentReply?) -> String {
        if agent.showsRules { return tr("Add a rule") }
        // (What was tapped is there in words: it only has to be sent.)
        if !topics.isEmpty { return AgentTopic.said(topics) }
        if !agent.offers.isEmpty, !agent.working { return tr("Ask for a change") }
        if reply?.kind == .asks || isNew == true { return tr("Or in your own words") }
        return agent.working || reply != nil ? tr("What else?") : tr("Ask for a plan")
    }

    // MARK: What can be done

    private var settle: Animation { Motion.choose(Motion.settle, reduceMotion: reduceMotion) }

    /// What is written in the line: a wish, or something to keep to.
    private func send(_ wish: String) {
        if agent.showsRules { return keep(wish) }
        // (What was tapped goes along with what was written.)
        let said = [topics.isEmpty ? "" : AgentTopic.wish(topics), wish].filter { !$0.isEmpty }
        guard !said.isEmpty else { return }
        say(.init(words: said.joined(separator: ". "), written: wish.isEmpty ? nil : wish))
    }

    private func keep(_ said: String) {
        guard !said.isEmpty else { return }
        guard animated(settle, { agent.keep(said) }) else {
            Haptics.warning()
            return toaster.show(tr("There is no room for more. Take something off first."))
        }
        rule = ""
        Haptics.add()
    }

    /// One of the things ready to be said over the field.
    private func take(_ next: AgentReply.Next, _ reply: AgentReply?) {
        if agent.showsRules { return keep(next.words) }
        if next.again { return agent.again() }
        say(.init(words: next.words, follows: reply != nil, own: next.own, deep: next.deep))
    }

    private func toggle(_ offer: AgentOffer) {
        animated(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion)) { agent.toggle(offer.id) }
        Haptics.select()
    }

    private func add() {
        animated(settle) { agent.add() }
        Haptics.success()
        if let title = reply?.title { UIAccessibility.post(notification: .announcement, argument: title) }
    }

    private func decline() {
        animated(settle) { agent.decline() }
        Haptics.select()
    }

    private func say(_ ask: Planner.Ask) {
        guard !agent.working else { return }
        writing = false
        router.selectedTask = nil
        Haptics.add()
        animated(settle) {
            agent.hear(ask)
            if agent.working { topics = [] }
        }
    }

    private func undo() {
        animated(settle) { agent.undo() }
        Haptics.select()
    }

    private func stop() {
        agent.stop()
        Haptics.select()
    }

    // MARK: What it has noticed

    private struct Notices: Hashable {
        let tasks: Int, open: Int, goals: [Goal], day: DayKey, scene: ScenePhase, rests: Bool
    }

    private func toggle(_ offer: String, of finding: Finding) {
        animated(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion)) { agent.toggle(offer, of: finding.id) }
        Haptics.select()
    }

    /// Yes: it is seen to be done, and then it is; and the next thing comes.
    private func take(_ finding: Finding) {
        guard taking == nil else { return }
        if let id = finding.starts {
            Haptics.open()
            if store.task(id)?.date != clock.today { store.move(id, to: clock.today) }
            router.startFocus(on: clock.today, hasOpen: true, first: id)
            return agent.leave(finding, taken: true)
        }
        Haptics.add()
        withAnimation(Motion.choose(Motion.out(Tokens.Motion.base), reduceMotion: reduceMotion)) { taking = finding.id }
        Task {
            // (Tasks that go to other days are felt as they land.)
            if case .load(let load) = finding.shows, !reduceMotion {
                try? await Task.sleep(for: .seconds(0.4))
                for _ in load.moves {
                    Haptics.select()
                    try? await Task.sleep(for: .seconds(0.08))
                }
            }
            try? await Task.sleep(for: .seconds(0.4))
            agent.take(finding)
            Haptics.success()
            try? await Task.sleep(for: .seconds(0.45))
            animated(settle) {
                agent.leave(finding, taken: true)
                taking = nil
            }
            agent.notice()
        }
    }

    private func leave(_ finding: Finding) {
        Haptics.select()
        animated(settle) { agent.leave(finding, taken: false) }
    }

    // MARK: What it goes by

    private struct Asks: Hashable {
        let scene: ScenePhase, day: DayKey, spent: Bool
    }

    /// Asked as the page opens and is come back to; out of tokens for the day, once more when they start over.
    private func ask() async {
        guard scene == .active else { return }
        await agent.look()
        guard agent.spent else { return }
        try? await Task.sleep(for: .seconds(AgentLimits.nextMidnight().timeIntervalSinceNow + 2))
        if !Task.isCancelled { await agent.look() }
    }
}

// MARK: - The agent and its words

/// The agent, what it says, and what a first week can be made of. With nothing under it, all of that stands in the middle of the
/// page; with something there, on top. Its words change in two beats, out and in, while everything goes to its new place.
private struct AgentTop<Under: View>: View {
    struct Shown: Equatable {
        var words: AgentHead.Words
        /// Something to choose from, or to answer, is under them.
        var under: Bool
        var face: CGFloat
        /// Nothing is under it.
        var alone: Bool
    }

    let now: Shown
    let look: AgentLooks.Look
    /// How high the page is, over its foot.
    let room: CGFloat
    /// What is under the words keeps its place, whatever they say: they reach up from it. As many of their lines as it counts on.
    var holds: Int?
    @ViewBuilder let under: Under
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Shown?
    @State private var turns: Set<AgentHead.Line> = []
    @State private var turn: Task<Void, Never>?
    /// When what is on its way out began to go.
    @State private var began: ContinuousClock.Instant?
    /// How high the agent's words are, on the way there.
    @State private var tall: CGFloat?
    /// There was something to choose from.
    @State private var chose = false

    private var move: Animation { reduceMotion ? .easeOut(duration: Tokens.Motion.reduced) : .smooth(duration: 0.4) }
    private var fade: Animation { reduceMotion ? .easeOut(duration: Tokens.Motion.reduced) : .smooth(duration: 0.3) }

    var body: some View {
        let shown = shown ?? now
        Places(middle: shown.alone ? 1 : 0, under: shown.under ? 1 : 0, head: tall.map { shown.face + AgentHead.gap + $0 } ?? 0, room: room,
               holds: holds.map { shown.face + AgentHead.gap + CGFloat($0) * Tokens.Typography.title.lineHeight }) {
            AgentHead(words: shown.words, look: look, size: shown.face, page: .agent, turns: turns, tall: { high in
                if tall == nil { tall = high } else if high != tall { withAnimation(move) { tall = high } }
            })
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity)
            Group { if chose { under } else { Color.clear.frame(height: 0) } }
                .opacity(shown.under ? 1 : 0)
                .allowsHitTesting(shown.under)
                .accessibilityHidden(!shown.under)
        }
        .growsInList()
        .onChange(of: now, initial: true) { _, now in change(to: now) }
    }

    /// One under the other: the agent with its words, the topics. What changes in height is a number of its own here: the list asks
    /// for the row's height all the way, and would be told the last one of a part that only grows itself.
    private struct Places: Layout {
        /// 1 in the middle of the room, 0 on top.
        var middle: CGFloat
        var under: CGFloat
        /// The agent with its words (0: not known yet).
        var head: CGFloat
        var room: CGFloat
        /// How high they are reckoned to be, for what is under them.
        var holds: CGFloat?

        private static var gap: CGFloat { 26 }

        var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
            get { .init(.init(middle, head), .init(under, room)) }
            set { (middle, head, under, room) = (newValue.first.first, newValue.first.second, newValue.second.first, newValue.second.second) }
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.replacingUnspecifiedDimensions().width
            return CGSize(width: width, height: tops(width, subviews).height)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let at = tops(bounds.width, subviews).at
            for (i, view) in subviews.enumerated() {
                view.place(at: CGPoint(x: bounds.midX, y: bounds.minY + at[i]), anchor: .top, proposal: ProposedViewSize(width: bounds.width, height: nil))
            }
        }

        private func tops(_ width: CGFloat, _ subviews: Subviews) -> (at: [CGFloat], height: CGFloat) {
            var high = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
            if head > 0 { high[0] = head }
            let own = holds.map { $0 * under + high[0] * (1 - under) } ?? high[0], all = own + under * (Self.gap + high[1])
            // (A little over the middle: what is said at the page's foot weighs more than its name on top.)
            let start = 4 + max(0, (room - all) * 0.46 - 4) * middle, top = max(0, start + own - high[0]), ends = max(start + all, top + high[0] + under * (Self.gap + high[1])) + 14
            return ([top, max(top + high[0], start + own) + Self.gap], ends + max(0, room - ends) * middle)
        }
    }

    private func change(to now: Shown) {
        if now.under { chose = true }
        guard let shown else { return self.shown = now }
        let lines = turns.union(shown.words.turned(to: now.words))
        guard now != shown || !turns.isEmpty else { return }
        turn?.cancel()
        guard !lines.isEmpty else {
            began = nil
            withAnimation(move) { self.shown = now }
            return withAnimation(fade) { turns = [] }
        }
        // (What is said is out before something else stands in its place; and where much moves, it waits for that.)
        let far = now.alone != shown.alone || now.under != shown.under
        // (More may change meanwhile, as the keyboard comes: what goes already isn't waited for anew.)
        let from: ContinuousClock.Instant = lines.isSubset(of: turns) ? began ?? .now : .now
        began = from
        turn = Task {
            withAnimation(.easeOut(duration: 0.1)) { turns = lines }
            try? await Task.sleep(until: from + .seconds(0.12), clock: .continuous)
            guard !Task.isCancelled else { return }
            began = nil
            withAnimation(move) { self.shown = now }
            try? await Task.sleep(for: .seconds(far ? 0.17 : 0.04))
            guard !Task.isCancelled else { return }
            withAnimation(fade) { turns = [] }
        }
    }
}

/// What a first week can be made of, to be tapped, as many as they like.
private struct AgentTopics: View {
    let all: [AgentTopic]
    let on: [AgentTopic]
    let tap: (AgentTopic) -> Void

    var body: some View {
        Rows(spacing: 8) {
            ForEach(Array(all.enumerated()), id: \.element) { i, topic in
                WordCapsule(word: topic.word, on: on.contains(topic)) { tap(topic) }
                    .modifier(AgentHead.ComesIn(page: .agent, after: 0.62 + Double(i) * 0.05))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("agent.topics")
    }

    /// Side by side, each line in the middle.
    private struct Rows: Layout {
        let spacing: CGFloat

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let rows = rows(proposal.width ?? .infinity, subviews)
            return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.map(\.height).reduce(0, +))
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            var y = bounds.minY
            for row in rows(bounds.width, subviews) {
                var x = bounds.midX - row.width / 2
                for i in row.items {
                    let size = subviews[i].sizeThatFits(.unspecified)
                    subviews[i].place(at: CGPoint(x: x, y: y + row.height / 2), anchor: .leading, proposal: ProposedViewSize(size))
                    x += size.width + spacing
                }
                y += row.height
            }
        }

        private func rows(_ width: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
            var out: [(items: [Int], width: CGFloat, height: CGFloat)] = []
            for i in subviews.indices {
                let size = subviews[i].sizeThatFits(.unspecified)
                if let last = out.last, last.width + spacing + size.width <= width + 0.5 {
                    out[out.count - 1] = (last.items + [i], last.width + spacing + size.width, max(last.height, size.height))
                } else {
                    out.append(([i], size.width, size.height))
                }
            }
            return out
        }
    }
}

// MARK: - The lines

/// Something it was told to keep to, on a card; the cross has it forget that.
private struct AgentRule: View {
    let rule: String
    let forget: () -> Void
    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        HStack(spacing: 0) {
            Text(rule)
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: forget) {
                Image(systemName: Icon.close)
                    .font(.icon(12))
                    .foregroundStyle(.ink3)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .accessibilityLabel(tr("Forget “{rule}”", ["rule": rule]))
        }
        .padding(.leading, Card.side)
        .padding(.trailing, 2)
        .frame(minHeight: TaskCard.line)
        .background { TaskCardFace(done: false, picked: false) }
        .cardRow(wide: !narrow)
    }
}

/// One card all the while, for what is offered and for the task it becomes: added, that is there in its place, what was dashed goes off
/// it, and the card goes to the task's height. (A task it would take away, or move, becomes an offer in the same way.)
private struct AgentCard<Task: View, Offer: View>: View {
    let offered: Bool
    @ViewBuilder let task: Task
    @ViewBuilder let offer: Offer
    /// How high it is, or was, as the one and as the other.
    @State private var asTask: CGFloat?
    @State private var asOffer: CGFloat?

    var body: some View {
        Turning(turned: offered ? 0 : 1, offered: offered, asTask: asTask, asOffer: asOffer) {
            // (It is there at once, and until the other covers it.)
            task
                .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(.linear(duration: 0.01).delay(Tokens.Motion.move))))
                // (On its way out it is no size at all.)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if !offered, $0 > 0 { asTask = $0 } }
            // (It comes and goes as one piece: the same words under it stay as black as they are.)
            offer
                .compositingGroup()
                .transition(.opacity)
                .zIndex(1)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if offered, $0 > 0 { asOffer = $0 } }
        }
        .growsInList()
    }

    private struct Turning: Layout {
        /// 0: an offer; 1: a task; and on the way between the two.
        var turned: CGFloat
        let offered: Bool
        let asTask: CGFloat?
        let asOffer: CGFloat?

        var animatableData: CGFloat {
            get { turned }
            set { turned = newValue }
        }

        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let width = proposal.replacingUnspecifiedDimensions().width
            let now = subviews.map { $0.sizeThatFits(.init(width: width, height: nil)).height }.max() ?? 0
            let offer = offered ? now : asOffer ?? now, task = offered ? asTask ?? now : now
            return CGSize(width: width, height: offer + (task - offer) * turned)
        }

        func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            for view in subviews { view.place(at: CGPoint(x: bounds.minX, y: bounds.minY), proposal: .init(width: bounds.width, height: nil)) }
        }
    }
}

/// One thing the agent would do: a card like the ones Day suggests, its edge and its box dashed, for it isn't there yet. A tap leaves it
/// out: it pales, and its tick is a plus, that brings it back.
struct AgentOfferRow: View {
    let offer: AgentOffer
    let goal: Goal?
    let today: DayKey
    let toggle: () -> Void
    @Environment(\.narrowWindow) private var narrow
    @TextScale(relativeTo: .callout) private var scale: CGFloat

    var body: some View {
        // (All of it stands where a task's card has it: `EditableTaskRow`.)
        let line = (narrow ? TaskCard.line : 48) * scale, note = note
        Button(action: toggle) {
            HStack(alignment: .top, spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    DashedBox(size: TaskCard.box)
                        .frame(width: TaskCard.column, height: line, alignment: .leading)
                    // (Whole: it is to be decided on.)
                    TaskLine(title: offer.title, goal: offer.goes ? nil : note, whole: true, goalBelow: narrow)
                        .strikethrough(offer.goes, color: .ink3)
                        .padding(.vertical, (narrow ? 14 : 13) * scale)
                        .padding(.trailing, 2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .opacity(offer.on ? 1 : 0.4)
                TakeSign(taken: offer.on)
                    .frame(width: 44, height: line)
            }
            .padding(.leading, 12)
            .padding(.trailing, 6)
            .frame(minHeight: line)
            .background {
                RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous)
                    .fill(.surface)
                    .strokeBorder(.ink4, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                    .opacity(offer.on ? 1 : 0.6)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel([offer.title, note].compactMap(\.self).joined(separator: ", "))
        .accessibilityValue(offer.on ? tr("In the plan") : tr("Left out"))
        .accessibilityHint(offer.on ? tr("Leaves it out") : tr("Takes it back in"))
        .accessibilityIdentifier("agent.offer")
    }

    /// The goal it leads to; and of a task that is there, what becomes of it: "Friday → Monday".
    private var note: String? {
        guard let task = offer.task else { return goal?.title }
        if offer.goes { return tr("Comes off the list") }
        let parts = [task.date != offer.day ? "\(day(task.date)) → \(day(offer.day))" : nil,
                     task.title != offer.title ? tr("Was “{title}”", ["title": task.title]) : nil,
                     task.size != offer.size ? offer.size.map { size in task.size.map { "\($0.tag) → \(size.tag)" } ?? SizeTag.spoken(size) } : nil].compactMap(\.self)
        return Phrase.of(parts)
    }

    private func day(_ day: DayKey) -> String {
        Dates.relative(day, today: today) ?? (abs(day.days(since: today)) < 7 ? Dates.dayName(day) : Dates.medium(day))
    }
}

/// A day's name over its tasks, as in Week.
private struct AgentDayName: View {
    let day: DayKey
    let today: DayKey
    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        PartName(name: Dates.relative(day, today: today) ?? Dates.dayName(day), note: Dates.short(day))
            .padding(.leading, narrow ? TaskCard.mark : 12)
            .padding(.top, 12)
            .padding(.bottom, 6)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

// MARK: - The foot

/// What can be said now, ready to be tapped: on the page at rest what else there is to ask for, after an answer what goes on from
/// it, and first of all, to take it back. While something is offered, it is to be decided on: that comes first, and is the one thing on
/// the page as black as this.
private struct AgentNext: View {
    struct Choice {
        /// What is done with those chosen: "Add 3".
        let word: String
        /// Any are chosen.
        let can: Bool
        let add, decline: () -> Void
    }

    let next: [AgentReply.Next]
    /// The first of them is what the agent itself speaks of: it is a little stronger than the others.
    var leads = false
    let undo: (() -> Void)?
    var choice: Choice?
    let say: (AgentReply.Next) -> Void

    /// What goes is out before something else stands in its place.
    private static var turn: AnyTransition {
        .asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.1)), removal: .opacity.animation(.easeOut(duration: 0.1)))
    }

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if let choice {
                    Button(action: choice.add) {
                        Text(choice.word)
                            .font(.token(Tokens.Typography.body, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .foregroundStyle(choice.can ? Color.onPrimary : .ink3)
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 16)
                            .frame(minHeight: 34)
                            .background(choice.can ? Color.primaryFill : .press, in: Capsule())
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .disabled(!choice.can)
                    .accessibilityIdentifier("agent.add")
                    .transition(Self.turn)
                    WordCapsule(word: tr("No, thanks"), action: choice.decline)
                        .accessibilityIdentifier("agent.decline")
                        .transition(Self.turn)
                }
                if let undo {
                    WordCapsule(word: tr("Undo"), acts: true, sign: { Image(systemName: Icon.back).font(.system(size: 11, weight: .bold)).foregroundStyle(.ink) }, action: undo)
                        .accessibilityIdentifier("agent.undo")
                        .transition(Self.turn)
                }
                ForEach(next, id: \.self) { said in
                    WordCapsule(word: said.word, acts: leads && said == next.first) { say(said) }
                        .accessibilityLabel(said.word)
                        .accessibilityIdentifier("agent.next")
                        .transition(Self.turn)
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .frame(height: 44)
    }
}

/// Tasks' field and Speak, with the agent's words: the arrow that sends them, and what stops it while it works.
private struct AgentField: View {
    @Binding var words: String
    var writing: FocusState<Bool>.Binding
    /// What it asks for; or (`said`) what is to be sent already, without a word written.
    let hint: String
    var said = false
    let ready: Bool
    let stop: (() -> Void)?
    let send: () -> Void

    static let height: CGFloat = 50
    private var height: CGFloat { Self.height }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: height / 2, style: .continuous)
        GlassGroup(spacing: FieldRound.gap) {
            HStack(alignment: .bottom, spacing: FieldRound.gap) {
                field(shape)
                SpeakButton(.compact, size: height)
                    // Speaking takes over from the keyboard.
                    .simultaneousGesture(TapGesture().onEnded { writing.wrappedValue = false })
                    .allowsHitTesting(!ready && stop == nil)
                    .accessibilityHidden(ready || stop != nil)
            }
        }
        .overlay(alignment: .bottomTrailing) { SendDisc(size: height, ready: ready, label: tr("Send"), identifier: "agent.send", stop: stop, send: send) }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        // (With the keyboard it moves as one piece.)
        .geometryGroup()
    }

    private func field(_ shape: RoundedRectangle) -> some View {
        TextField(text: $words, prompt: Text(hint).foregroundStyle(said ? .ink : .ink3), axis: .vertical) { Text(hint) }
            .font(.token(Tokens.Typography.callout))
            .foregroundStyle(.ink)
            .lineLimit(1...4)
            .focused(writing)
            .accessibilityIdentifier("agent.field")
            // (A field of several lines takes Return for a new one, or lets go of the keyboard with it: here it sends.)
            .onSubmit { if ready { send() } }
            .onChange(of: words) { _, now in
                guard now.contains("\n") else { return }
                words = now.replacingOccurrences(of: "\n", with: "")
                if ready { send() } else { writing.wrappedValue = false }
            }
            .padding(.vertical, 14)
            .padding(.leading, FieldRound.words)
            .padding(.trailing, 18)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .contentShape(shape)
            .onTapGesture { writing.wrappedValue = true }
            // (While the agent works it isn't written in. Not `disabled`: once it could be again, the keyboard would be back with
            // it, over what the agent has just planned.)
            .allowsHitTesting(stop == nil)
            .accessibilityRespondsToUserInteraction(stop == nil)
            .glassSurface(shape)
    }
}

private extension String {
    /// A sentence ends with something.
    var ended: String { last.map { ".?!…:".contains($0) } ?? true ? self : self + "." }
}
