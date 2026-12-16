import SwiftUI

/*
 * The Agent page (the web's AgentView.tsx): it starts your day, you finish it. Every morning (once the person asked for it,
 * and allowed the AI) the agent goes through the day's open tasks and starts the ones it can. The page is the day's
 * column, as in Tasks: a sentence on the morning, then the tasks the agent has something for (what needs the person
 * first), the line to give it one more, and folded away, the tasks it left to the person and the ones done.
 */
struct AgentScreen: View {
    let user: AppUser

    @Environment(AgentModel.self) private var agent
    @Environment(TaskStore.self) private var store
    @Environment(TodayClock.self) private var clock
    @Environment(Router.self) private var router
    @Environment(Toaster.self) private var toaster
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// One result open at a time; the agent's questions stay open (with their fields) unless folded away.
    @State private var openId: String?
    @State private var folded: Set<String> = []
    @State private var leftOpen = false
    @State private var doneOpen = false
    /// Tasks just ticked off, still in their place for a moment.
    @State private var settling: Set<String> = []
    /// What waits for the person's answer to the AI question (AIConsent): Allow carries it out.
    @State private var askingAI: AIAsk?
    /// Today's tasks have been asked for (or were here already, from the device's copy).
    @State private var tasksReady = false

    private var today: DayKey { clock.today }
    private var actions: TaskActions { TaskActions(store: store, toaster: toaster, today: today) }

    var body: some View {
        @Bindable var router = router
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: narrow ? .infinity : DayScreen.column, alignment: .leading)
            .padding(.horizontal, narrow ? 16 : 24)
            .padding(.top, narrow ? 20 : 28)
            .padding(.bottom, narrow ? 24 : 64)
            .frame(maxWidth: .infinity)
        }
        .pageTopMargin()
        .scrollDismissesKeyboard(.interactively)
        .background(.surface)
        .animation(TaskActions.motion(Motion.settle), value: order)
        .task(id: today) {
            if !store.tasks(on: today).isEmpty { tasksReady = true }
            await store.load(today...today)
            tasksReady = true
        }
        .task {
            // The page opened: what happened meanwhile.
            if agent.page == nil { await agent.load() }
        }
        .aiQuestion($askingAI) { $0.then() }
        .sheet(isPresented: $router.showAgentSettings) {
            AgentSettingsSheet()
        }
        .accessibilityIdentifier("agent.page")
    }

    /// Asks the AI question first where the person hasn't allowed the AI (nothing goes to Claude before); Allow carries on.
    private func withAI(_ then: @escaping () -> Void) {
        if AIConsent.shared.granted { then() } else { askingAI = AIAsk(then: then) }
    }

    // MARK: What the page shows

    /// The day's tasks in the day's own order.
    private var tasks: [TaskItem] { TaskSorting.sorted(store.tasks(on: today), by: .manual) }

    private var items: [String: AgentItem] {
        Dictionary((agent.page?.items ?? []).map { ($0.taskId, $0) }, uniquingKeysWith: { _, b in b })
    }

    /// The rows in order, for the animation as they move.
    private var order: [String] {
        let l = layout
        return l.main.map(\.id) + ["|"] + l.left.map(\.id) + ["|"] + l.done.map(\.id)
    }

    private struct Layout {
        var main: [TaskItem] = []
        var left: [TaskItem] = []
        var done: [TaskItem] = []
        var pending: [AgentModel.Giving] = []
        var reading: String?
        var open: [TaskItem] = []
    }

    /// While the agent goes through the day the rows keep the day's order and fill in one by one. After it, what it made
    /// comes first (the morning's by what needs the person, then the tasks given to it since, in turn); the tasks it left
    /// stay folded away; a task it hasn't seen waits in the list for the morning (or, the morning over, is the person's).
    private var layout: Layout {
        guard let page = agent.page else { return Layout() }
        let tasks = tasks
        let items = items
        let running = agent.working
        let run = page.run
        let ended = !running && run?.endedAt != nil
        let giving = Set(agent.giving.map(\.id))
        let finished = { (t: TaskItem) in t.done && !settling.contains(t.id) }
        var l = Layout()
        l.open = tasks.filter { !finished($0) }
        l.done = tasks.filter(finished)
        // A task given to the agent on another device shows here while the agent reads it.
        let made = { (t: TaskItem) -> Bool in
            guard let i = items[t.id] else { return false }
            return i.kind != .none || i.working
        }
        l.main = l.open
        if !running {
            let place = Dictionary(tasks.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
            let end = run?.endedAt
            let morning = { (i: AgentItem) in end == nil || i.createdAt <= end! }
            // A question for the person first, a job for Claude on the web last.
            let rank = { (i: AgentItem) in i.question != nil ? 0 : i.kind == .web ? 2 : 1 }
            let mine = l.open.filter { made($0) && !giving.contains($0.id) }.sorted { a, b in
                let x = items[a.id]!, y = items[b.id]!
                if morning(x) != morning(y) { return morning(x) }
                if morning(x) {
                    if rank(x) != rank(y) { return rank(x) < rank(y) }
                    return place[a.id, default: 0] < place[b.id, default: 0]
                }
                return x.createdAt < y.createdAt
            }
            let rest = l.open.filter { !made($0) && !giving.contains($0.id) }
            let unseen = rest.filter { items[$0.id] == nil }
            l.left = rest.filter { items[$0.id] != nil || ended }
            l.main = mine + l.open.filter { giving.contains($0.id) } + (ended ? [] : unseen)
        }
        l.pending = agent.giving.filter { g in !tasks.contains { $0.id == g.id } }
        // The task the morning is reading now: the first of its tasks without a result yet.
        if running {
            let pass = agent.pass ?? l.open.filter { items[$0.id] == nil }.map(\.id)
            l.reading = pass.first { items[$0] == nil }
        }
        return l
    }

    @ViewBuilder
    private var content: some View {
        if let page = agent.page, tasksReady {
            let l = layout
            status(page, layout: l)
                .padding(.leading, 30)
                .padding(.trailing, 12)
                .padding(.bottom, 20)
            let empty: String? = l.main.count + l.pending.count > 0 ? nil
                : tasks.isEmpty ? "Nothing planned for today." : l.open.isEmpty ? "All done for today." : nil
            if let empty {
                Text(empty)
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink3)
                    .padding(.leading, 42)
                    .padding(.trailing, 12)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
            } else {
                VStack(spacing: 6) {
                    ForEach(l.main) { task in
                        let item = items[task.id]
                        AgentRow(task: task, item: item, reading: task.id == l.reading || agent.giving.contains { $0.id == task.id },
                                 running: agent.working, busy: agent.busy[task.id], left: page.left, open: isOpen(task, item),
                                 toggle: { toggle(task, item) }, tick: { tick(task) }, withAI: withAI) { words in
                            withAI { Task { await answer(task, words) } }
                        }
                    }
                    ForEach(l.pending) { g in
                        PendingAgentRow(title: g.title)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Today’s tasks")
            }
            if page.run?.endedAt != nil, !agent.working, !agent.spent {
                GiveLine { title in await give(title) }
                    .padding(.top, 6)
            }
            if !l.left.isEmpty {
                fold("Left to you", tasks: l.left, open: $leftOpen, identifier: "agent.left")
            }
            if !l.done.isEmpty {
                fold("Done", tasks: l.done, open: $doneOpen, identifier: "agent.done")
            }
        } else if agent.failed {
            VStack(alignment: .leading, spacing: 18) {
                Text("The agent didn’t load. Check your connection and try again.")
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") { Task { await agent.load() } }
                    .buttonStyle(OutlineButtonStyle())
            }
            .padding(.leading, 42)
            .padding(.trailing, 12)
        }
    }

    // MARK: The morning in a sentence

    @ViewBuilder
    private func status(_ page: AgentDay, layout l: Layout) -> some View {
        let spentMorning = page.left < page.need.morning
        VStack(alignment: .leading, spacing: 0) {
            if agent.working {
                // Its own morning counts the tasks it took; one under way elsewhere, those it has seen and those still waiting.
                let pass = agent.pass ?? l.open.filter { items[$0.id] == nil }.map(\.id)
                let seen = page.run?.seen ?? 0
                let n = max(1, agent.pass.map(\.count) ?? seen + pass.count)
                let i = if let own = agent.pass, let reading = l.reading { (own.firstIndex(of: reading) ?? 0) + 1 } else { min(n, agent.pass != nil ? n : seen + 1) }
                let title = tasks.first { $0.id == l.reading }?.title
                heading("Going through your day…")
                Text(title.map { "Task \(AgentWords.num(i)) of \(AgentWords.num(n)) · \($0)" } ?? "Task \(AgentWords.num(i)) of \(AgentWords.num(n))")
                    .type(Tokens.Typography.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
                    .modifier(Pulse())
                    .padding(.top, 2)
            } else if let said = AgentWords.said(page: page, model: agent) {
                heading(said.head)
                if let sub = said.sub {
                    Text(sub)
                        .type(Tokens.Typography.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                if page.run?.endedAt == nil {
                    Button("Go on") { go() }
                        .buttonStyle(AgentButtonStyle(kind: .go))
                        .disabled(spentMorning)
                        .padding(.top, 18)
                        .accessibilityIdentifier("agent.go")
                }
            } else {
                heading("Let the agent start your day")
                Text(AgentWords.lead)
                    .type(Tokens.Typography.body)
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 640, alignment: .leading)
                    .padding(.top, 8)
                let note = spentMorning ? AgentModel.spentText(page.left)
                    : page.auto ? "A morning takes about \(AgentWords.num(AgentRules.morningAbout)) of your \(AgentWords.num(page.limit)) tokens."
                    : "Today, then every morning. A morning takes about \(AgentWords.num(AgentRules.morningAbout)) of your \(AgentWords.num(page.limit)) tokens."
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { goButton(spentMorning); goNote(note).fixedSize() }
                    VStack(alignment: .leading, spacing: 8) { goButton(spentMorning); goNote(note) }
                }
                .padding(.top, 18)
            }
        }
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .type(Tokens.Typography.title2, weight: .semibold)
            .tracking(-0.4)
            .foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("agent.heading")
    }

    private func goButton(_ spent: Bool) -> some View {
        Button("Go through my day") { go() }
            .buttonStyle(AgentButtonStyle(kind: .go))
            .disabled(spent)
            .accessibilityIdentifier("agent.go")
    }

    private func goNote(_ text: String) -> some View {
        Text(text)
            .type(Tokens.Typography.footnote)
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Folds

    private func fold(_ label: String, tasks: [TaskItem], open: Binding<Bool>, identifier: String) -> some View {
        VStack(spacing: 0) {
            DayFoldRow(label: label, count: tasks.count, open: open.wrappedValue, identifier: identifier) {
                withAnimation(TaskActions.motion(open.wrappedValue ? Motion.in(Tokens.Motion.base) : Motion.out())) { open.wrappedValue.toggle() }
            }
            .padding(.horizontal, narrow ? -12 : 0)
            if open.wrappedValue {
                VStack(spacing: 6) {
                    ForEach(tasks) { t in
                        PlainAgentRow(task: t) { tick(t) }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 4)
                .transition(.opacity)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label == "Done" ? "Tasks you have done" : "Tasks the agent left to you")
            }
        }
        .padding(.top, 2)
    }

    // MARK: Doing

    private func isOpen(_ task: TaskItem, _ item: AgentItem?) -> Bool {
        item?.kind == .ask ? !folded.contains(task.id) : openId == task.id
    }

    private func toggle(_ task: TaskItem, _ item: AgentItem?) {
        withAnimation(TaskActions.motion(Motion.out(Tokens.Motion.move))) {
            if item?.kind == .ask {
                if folded.contains(task.id) { folded.remove(task.id) } else { folded.insert(task.id) }
            } else {
                openId = openId == task.id ? nil : task.id
            }
        }
    }

    /// The task's box: ticked here, it is done everywhere (and ⌘Z or a shake takes it back, as in Tasks). A task just
    /// ticked off stays in its place for a moment before it goes down to Done.
    private func tick(_ task: TaskItem) {
        let closing = !task.done
        if closing { settling.insert(task.id) }
        actions.toggle(task)
        guard closing else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            _ = withAnimation(TaskActions.motion(Motion.settle)) { settling.remove(task.id) }
        }
    }

    /// What the agent made, opened; left to the person after all, it says so (the row goes down to the others).
    private func show(_ item: AgentItem) {
        withAnimation(TaskActions.motion(Motion.out(Tokens.Motion.move))) {
            if item.kind == .none {
                toaster.show("Nothing the agent can start here. It’s under Left to you.")
            } else if item.kind != .ask {
                openId = item.taskId
            } else {
                folded.remove(item.taskId)
            }
        }
    }

    private func tellMade(_ title: String, _ item: AgentItem) {
        if item.kind != .none { agent.tell(AgentWords.said(title: title, item: item, left: agent.page?.left ?? 0)) }
    }

    private func answer(_ task: TaskItem, _ words: String) async {
        guard let item = await agent.answer(task.id, words) else { return }
        show(item)
        tellMade(task.title, item)
    }

    private func go() {
        withAI { Task { await agent.run() } }
    }

    /// A task for the agent: a new one joins the day; the day's own task by these words gets another go, or opens. True
    /// when the words are taken (they come back to the line when nothing came of them).
    private func give(_ title: String) async -> Bool {
        let same = tasks.sorted { $0.createdAt < $1.createdAt }.first { Self.sameTitle($0.title) == Self.sameTitle(title) }
        if same?.done == true {
            toaster.show("That one is already done.")
            return true
        }
        if let same, let had = items[same.id], had.kind != .none {
            show(had)
            return true
        }
        guard AIConsent.shared.granted else {
            askingAI = AIAsk { Task { _ = await give(title) } }
            return false
        }
        switch await agent.give(title, id: same?.id ?? UUID().uuidString.lowercased()) {
        case .success(let item):
            show(item)
            tellMade(title, item)
            return true
        case .failure(let problem):
            // Done already, or on its way from another device: nothing to try again.
            return problem.code == "done" || problem.code == "working"
        }
    }

    /// Two writings of a title are the same task: letters and digits alike, whatever the case and the marks between them.
    static func sameTitle(_ s: String) -> String {
        s.precomposedStringWithCompatibilityMapping.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }
}

/// Something waiting for the AI question's answer: Allow carries it out.
struct AIAsk: Identifiable {
    let id = UUID()
    let then: () -> Void
}

/// Words that breathe while the agent is at work, and stay readable as they do (still with Reduce Motion).
struct Pulse: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    func body(content: Content) -> some View {
        content
            .opacity(dim ? 0.7 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { dim = true }
            }
    }
}

/// The page's buttons: its one big black one (`go`), the small black one of a result (`primary`), and the quiet ones
/// beside it (`plain`). Each takes taps in a 44-point band, however small it looks.
struct AgentButtonStyle: ButtonStyle {
    enum Kind { case go, primary, plain }
    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.narrowWindow) private var narrow

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: kind == .go ? 10 : Tokens.Radius.sm, style: .continuous)
        let height: CGFloat = kind == .go ? (narrow ? 40 : 34) : (narrow ? 34 : 30)
        configuration.label
            .font(.token(kind == .go ? Tokens.Typography.body : Tokens.Typography.footnote, weight: kind == .plain ? .medium : .semibold))
            .labelStyle(AgentLabelStyle())
            .foregroundStyle(kind == .plain ? Color.ink : .onPrimary)
            .lineLimit(1)
            .padding(.horizontal, kind == .go ? 15 : kind == .primary ? 13 : 10)
            .frame(minHeight: height)
            .background(kind == .plain ? (configuration.isPressed ? Color.surface3 : .clear) : .primaryFill, in: shape)
            .opacity(isEnabled ? (configuration.isPressed && kind != .plain ? 0.85 : 1) : 0.4)
            .scaleEffect(configuration.isPressed && kind != .plain ? 0.98 : 1)
            .animation(.easeOut(duration: Tokens.Motion.press), value: configuration.isPressed)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

private struct AgentLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}

/// A task for the agent, written under the list: Return gives it. The words leave the line as the task joins the list,
/// and come back when nothing came of them (offline, say), unless something new was typed meanwhile.
private struct GiveLine: View {
    let give: (String) async -> Bool
    @State private var value = ""
    @FocusState private var focused: Bool
    @Environment(\.narrowWindow) private var narrow

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.ink2)
                .frame(width: 18, height: 18)
                .background(.surface2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.line2, lineWidth: 1))
                .frame(width: 30, alignment: .leading)
                .accessibilityHidden(true)
            TextField("Give the agent a task", text: $value)
                .font(.system(size: narrow ? 16 : 15))
                .foregroundStyle(.ink)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit {
                    // The words as they are now (the last letter typed may not be drawn yet).
                    let title = AgentRules.oneLine(value).trimmingCharacters(in: .whitespaces)
                    guard !title.isEmpty else { return }
                    value = ""
                    focused = true
                    Task {
                        let taken = await give(title)
                        if !taken, value.isEmpty { value = title }
                    }
                }
                .onChange(of: value) { _, now in
                    if now.count > TaskItem.titleMax { value = String(now.prefix(TaskItem.titleMax)) }
                }
                .accessibilityIdentifier("agent.give")
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .frame(minHeight: 48)
        .background {
            if focused {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(.surface)
                    .elevation(Tokens.Shadow.write, cornerRadius: 10)
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.ink4, lineWidth: 1))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .animation(.easeOut(duration: Tokens.Motion.fast), value: focused)
    }
}
