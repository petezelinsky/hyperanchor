import SwiftUI

/// What is being written on an open goal, until Save (`GoalDraft` on the web).
struct GoalDraft: Equatable {
    var title: String
    var notes: String
    var due: GoalMath.Due
    var ai: Bool
    /// A tick a day, on so many days (nil: it is reached step by step).
    var run: Days?

    /// How many days, and which of the week.
    struct Days: Equatable {
        var count = Rhythm.usual
        var on = Weekdays.every

        /// The day it ends on, begun `today` with so many done.
        func ends(from today: DayKey, done: Int = 0, without: Set<DayKey> = []) -> DayKey {
            Run.dates(from: today, count: max(1, count - done), on: on, without: without).last ?? today
        }
    }

    /// The AI plans every new goal, unless the person said no to the AI. (One that is ticked every day has nothing to plan: this is
    /// how it goes on should it go step by step.)
    @MainActor
    init(_ goal: Goal?, run: Run? = nil) {
        title = goal?.title ?? ""
        notes = goal?.notes ?? ""
        due = goal.map(GoalMath.Due.init(of:)) ?? .noRush
        let plans = AIOffer.shared.usage?.features?.goals != false && AIConsent.shared.answer != .no
        ai = run == nil ? goal?.ai ?? plans : plans
        self.run = run.map { Days(count: $0.count, on: $0.days) }
    }

    /// The title as it is kept: spaces run together, none at the ends.
    var cleanTitle: String { title.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    var cleanNotes: String { notes.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// What saving changes about `goal` (`changes` on the web).
    func patch(for goal: Goal) -> GoalPatch {
        var patch = GoalPatch()
        let title = cleanTitle
        if !title.isEmpty && title != goal.title { patch.title = title }
        if cleanNotes != goal.notes { patch.notes = cleanNotes }
        if run == nil, due != GoalMath.Due(of: goal) { patch.due = due.patch }
        if run == nil, ai != goal.ai { patch.ai = ai }
        return patch
    }

    /// Something was written and not saved: the sheet doesn't close by a swipe then.
    func isDirty(for goal: Goal?, since begun: GoalDraft) -> Bool {
        // (A new one without a name isn't one yet: whatever else was tried out, there is nothing to lose.)
        guard let goal else {
            return cleanTitle != begun.cleanTitle || cleanNotes != begun.cleanNotes || !cleanTitle.isEmpty && (due != begun.due || ai != begun.ai || run != begun.run)
        }
        return !patch(for: goal).isEmpty || run != begun.run
    }
}

/// A goal open: on iPhone a sheet as tall as the screen, on iPad a large sheet with the card on top. Its bar says Goal (or
/// New goal) and holds the menu (reached, delete) and Close; below, the face with the title to write in, what the goal
/// is about and by when; for a goal already kept, what was done and what is next. "Plan with ✦ AI" and Save stay at the
/// foot. Close leaves without saving, and asks first when something was written; a swipe down then does nothing. The way
/// to Tasks keeps what was written.
///
/// A goal that is kept opens to be looked at and gone on with: its days and steps are ticked, and nothing else changes under a finger.
/// Its words, its date and its days are written on once Edit is picked in the menu (`edits`); Save, or Cancel, and it is there to be
/// looked at again.
struct GoalSheet: View {
    /// How the sheet was left, for the page behind it.
    enum End {
        case closed
        case saved(Goal, isNew: Bool)
        case reach(Goal)
        case delete(Goal)
        case openTasks
        /// All the goals on one road, the Roadmap, with this one among them.
        case openRoad(Goal)
    }

    let goalId: String?
    /// Opened from its weeks: scrolled to what was done.
    let toDone: Bool
    /// The goal's own road is in the card, in place of the lists of what was done and what is next.
    let road: Bool
    /// Opened from that road on the Roadmap: the card doesn't tell it again.
    let onRoad: Bool
    let onEnd: (End) -> Void

    @Environment(GoalStore.self) private var goals
    @Environment(TaskStore.self) private var tasks
    @Environment(TodayClock.self) private var clock
    @Environment(Toaster.self) private var toaster
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft: GoalDraft
    /// Edit was picked: its words and its date can be changed. (A new one is nothing else.)
    @State private var edits = false
    /// How it is reached was picked by hand: the title has no say in it any more.
    @State private var wayPicked = false
    @State private var askDelete = false
    /// Close pressed with something written and not saved.
    @State private var askDiscard = false
    /// The month to pick the day from is open.
    @State private var picking = false
    /// How many days is being written, with the keyboard's figures.
    @State private var counting = false
    /// The sheet's width: iPad lays the goal out in two columns when there is room.
    @State private var width: CGFloat = 1000
    /// What of the page is in sight, over the foot and the keyboard.
    @State private var room: CGFloat = 1000
    /// "Plan with ✦ AI" or "Turn it on" pressed before the person allowed the AI: the question comes first.
    @State private var askingAI: AskedAI?
    /// ↓ (a keyboard): what was done, brought into view.
    @State private var toDoneRequest: UUID?
    @FocusState private var focus: GoalSheetField?
    /// The room a toast takes at the bottom of the page: its height and the 20 points under it.
    @ScaledMetric(relativeTo: .footnote) private var toastRoom: CGFloat = 76

    /// What it began with: a goal offered is there to be kept as it is, and nothing is lost when it isn't.
    @State private var begun: GoalDraft

    init(goal: Goal?, run: Run? = nil, begun: GoalDraft? = nil, toDone: Bool, road: Bool = false, onRoad: Bool = false, onEnd: @escaping (End) -> Void) {
        let begun = begun ?? GoalDraft(goal, run: run)
        _begun = State(initialValue: begun)
        goalId = goal?.id
        self.toDone = toDone
        self.road = road
        self.onRoad = onRoad
        self.onEnd = onEnd
        _draft = State(initialValue: begun)
    }

    private var goal: Goal? { goals.goal(goalId) }
    /// The days it is ticked off on, as they stand (all of them done, for the moment before the goal goes).
    private var run: Run? { goalId.flatMap { tasks.run(ofGoal: $0) ?? (begun.run == nil ? nil : Run.finished(of: tasks.tasks(ofGoal: $0))) } }
    /// It is reached by a tick a day, as it is set now.
    private var daily: Bool { draft.run != nil && !won }
    private var dirty: Bool { writes && draft.isDirty(for: goal, since: begun) }
    /// It is being written: a new one, or one that is there and is edited.
    private var writes: Bool { goalId == nil || edits }
    private var today: DayKey { clock.today }
    private var aiOffered: Bool { AIOffer.shared.usage?.features?.goals != false }
    private var won: Bool { goal?.reached ?? false }
    private var progress: GoalMath.Progress {
        guard let goal else { return .none(today: today) }
        return GoalMath.goalProgress(goal, steps: tasks.tasks(ofGoal: goal.id).filter { !leaving.contains($0.id) }, today: today)
    }
    /// It was ticked every day, and is to go step by step now: the days ahead go once that is saved.
    private var leaving: Set<String> { daily || won ? [] : Set(run?.open.map(\.id) ?? []) }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        if road { card } else if narrow || width < 640 { column } else { spread }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                }
                // (A tap where there is nothing puts the keyboard away: the figures' one has no key for that.)
                .background { Color.clear.contentShape(Rectangle()).onTapGesture { UIResponder.current?.resignFirstResponder() } }
                .scrollDismissesKeyboard(.interactively)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
                // While a toast shows, the end of the page (the step being written, Open Tasks) scrolls up above it.
                .safeAreaPadding(.bottom, toaster.current == nil ? 0 : toastRoom)
                .animation(Motion.choose(Motion.settle, reduceMotion: reduceMotion), value: toaster.current == nil)
                .task {
                    guard toDone else { return }
                    try? await Task.sleep(for: .milliseconds(80))
                    proxy.scrollTo("done", anchor: .top)
                }
                // The field written in stays in sight above the keyboard and the foot riding on it: as the keyboard comes
                // up, and as each step written lengthens the list above the field.
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                    reveal(proxy, after: .milliseconds(80))
                }
                .onChange(of: toDoneRequest) { _, request in
                    guard request != nil else { return }
                    withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { proxy.scrollTo("done", anchor: .top) }
                }
                .onChange(of: progress.open.count) { _, _ in
                    if focus == .step { reveal(proxy, after: .zero) }
                }
                .onChange(of: toaster.current?.id) { _, toast in
                    if toast != nil, focus == .step { reveal(proxy, after: .milliseconds(50)) }
                }
            }
            // Toasts (a step taken, with Undo) float above the foot, and above the keyboard while it is up.
            .toastHost()
            // Esc, ⌘↵ and ↓ (what was done) while nothing is being typed (while it is, Close and Save answer Esc and ⌘↵
            // themselves).
            .background {
                PageKeys(keys: goal == nil ? [.escape, .save] : [.escape, .save, .down],
                         active: focus == nil && !askDelete && !askDiscard && !picking && askingAI == nil) { key in
                    if key == .escape { close() } else if key == .down { toDoneRequest = UUID() } else if writes { saveNow() }
                }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
            // (A reached goal's road goes down to the end.)
            .background(road && won ? .sheetBand : .elevated)
            // (A reached goal has nothing left to plan. Save comes once there is something to.)
            .safeAreaInset(edge: .bottom, spacing: 0) { if road ? footed : writes { foot } }
            .navigationTitle(goal == nil ? tr("New goal") : edits ? tr("Edit goal") : road ? "" : tr("Goal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { tools }
            .toolbarColorScheme(road && won ? .dark : nil, for: .navigationBar)
        }
        .modifier(ShakeToUndo(free: !askDelete && !askDiscard && !picking && askingAI == nil))
        .tint(.ink)
        .sheetSurface(.elevated)
        .interactiveDismissDisabled(dirty)
        // Allowed: what asked carries on.
        .aiQuestion($askingAI, feature: { _ in "Plan with AI" }) { asked in
            draft.ai = true
            if asked == .turnOn, let goal { goals.update(goal.id, GoalPatch(ai: true)) }
            if asked == .saving { finish() }
        }
        // (Not allowed: the goal is kept all the same, without the AI.)
        .onChange(of: askingAI) { asked, now in
            guard asked == .saving, now == nil, !AIConsent.shared.granted else { return }
            draft.ai = false
            finish()
        }
        .task {
            // A new goal: the keyboard comes up for its title once the sheet is in place.
            guard goalId == nil, begun.title.isEmpty else { return }
            try? await Task.sleep(for: .milliseconds(450))
            focus = .title
        }
        // (While it is looked at it is what it is by now, whoever changed it: this sheet, the agent, another device.)
        .onChange(of: GoalDraft(goal, run: run)) { _, now in if !writes { (begun, draft) = (now, now) } }
        .onChange(of: draft.title) { _, title in
            if title.isLonger(than: Goal.titleMax) { draft.title = title.cut(to: Goal.titleMax) }
            // "30 days of yoga", "Read every day": it says itself how it is reached.
            guard goalId == nil, !wayPicked else { return }
            let days = Rhythm.read(title).flatMap { $0.weekly ? GoalDraft.Days(count: $0.count ?? Rhythm.usual, on: $0.days) : nil }
            if days != draft.run { withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { draft.run = days } }
        }
        .onChange(of: draft.notes) { _, notes in
            if notes.isLonger(than: Goal.notesMax) { draft.notes = notes.cut(to: Goal.notesMax) }
        }
    }

    // MARK: Layouts

    /// iPhone (and a narrow iPad sheet): the face at the top, full width; the details; what was done; what is next.
    private var column: some View {
        VStack(spacing: 0) {
            if edits {
                // (Its title is written in the field with the rest of its words.)
            } else if narrow {
                face(.flow)
                    .padding(EdgeInsets(top: 20, leading: 20, bottom: 12, trailing: 20))
                    .environment(\.goalInks, .of(won: won, dark: scheme == .dark))
                    .background { if won { GoalMaterial() } }
            } else {
                GoalCardShell(won: won) { face(.cover) }
                    .padding(.top, 24)
                    .padding(.bottom, 8)
            }
            if writes || narrow && !draft.notes.isEmpty {
                details
                    .padding(EdgeInsets(top: 8, leading: 20, bottom: 24, trailing: 20))
            }
            if edits {
                // (What is changed stands alone.)
            } else if daily, let run {
                section { chart(run) }
            } else if let goal {
                section { done(goal) }
                    .id("done")
                section { next(goal) }
            }
        }
    }

    /// On iPhone: the card itself, as large as the screen, in the order it has on the page: the title and what
    /// it is about, the days, the weeks. Under them its road; the date it is due by, last.
    private var card: some View {
        VStack(spacing: 0) {
            words
                .padding(EdgeInsets(top: edits ? 8 : 10, leading: 20, bottom: edits ? 14 : 18, trailing: 20))
                .environment(\.goalInks, .of(won: won, dark: scheme == .dark))
                // (Reached, it is the square it came from, unfolded: the same graphite, up to the sheet's top.)
                .environment(\.colorScheme, won ? .dark : scheme)
                // (Pulled down, there is more of the same over it.)
                .background { Group { if won { GoalMaterial() } else { Color.elevated } }.padding(.top, -900) }
            if edits {
                // (What is changed stands alone: its days and its road are there again after Save.)
            } else if daily, let run {
                VStack(spacing: 4) {
                    HStack(spacing: 0) {
                        PartName(name: RunWords.days(run.days), note: run.ends.map { RunWords.until($0, today: today, short: true) })
                        Spacer(minLength: 12)
                        if let goal, !onRoad { WholeRoadLink { leaveFor(.openRoad(goal)) } }
                    }
                    .frame(height: 44)
                    .padding(.horizontal, 10)
                    chart(run)
                }
                .padding(EdgeInsets(top: 10, leading: 10, bottom: 20, trailing: 10))
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(.sheetBand)
                .hairline(.top)
                .hairline(.bottom)
            } else if let goal, !daily, won || !onRoad {
                GoalRoad(goal: goal, due: won ? .init(of: goal) : draft.due, ai: draft.ai && goal.ai && aiOffered && !goal.reached, today: today, without: leaving, focus: $focus) { leaveFor(.openRoad(goal)) }
                .padding(EdgeInsets(top: 10, leading: 20, bottom: 14, trailing: 20))
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .background(.sheetBand)
                .hairline(.top)
                .overlay { if !won { Color.clear.hairline(.bottom).allowsHitTesting(false) } }
                .id("done")
            }
            if !won, writes {
                way.padding(EdgeInsets(top: 4, leading: 20, bottom: 24, trailing: 20))
                    .transition(.opacity)
            }
        }
    }

    /// The title, and what it is about. What can be written on lies on gray, as wide as what is chosen under it.
    private var words: some View {
        face(.flow, words: AnyView(GoalDetails(draft: $draft, today: today, focus: $focus, phone: true, calendar: $picking, part: .words, reads: !writes)))
            .padding(EdgeInsets(top: edits ? 13 : 0, leading: edits ? 16 : 0, bottom: edits ? 14 : 0, trailing: edits ? 16 : 0))
            .background { RoundedRectangle(cornerRadius: Card.radius, style: .continuous).fill(.press).opacity(edits ? 1 : 0) }
    }

    /// On to another page: what is written here is kept.
    private func leaveFor(_ end: End) {
        keep()
        onEnd(end)
    }

    /// Every day of it, to be ticked.
    private func chart(_ run: Run) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RunChart(run: run, today: today) { tick(run, $0) }
            Text(tr("Miss a day, and it moves to the end."))
                .type(Tokens.Typography.footnote)
                .foregroundStyle(.ink3)
                .padding(.horizontal, 10)
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    /// iPad: beside the card, what it is about and how it is reached, as they are written.
    private var details: some View {
        VStack(alignment: .leading, spacing: 16) {
            if edits { words } else {
                GoalDetails(draft: $draft, today: today, focus: $focus, phone: narrow, calendar: $picking, part: .words, reads: !writes)
            }
            if !won, writes { way }
        }
    }

    /// iPad: beside the card of a goal that is kept, what it is gone on with: its days, or its next steps; of a reached one, what was done.
    @ViewBuilder
    private func goingOn(_ goal: Goal) -> some View {
        if won {
            done(goal).id("done")
        } else if daily, let run {
            VStack(alignment: .leading, spacing: 10) {
                PartName(name: RunWords.days(run.days), note: run.ends.map { RunWords.until($0, today: today, short: true) })
                chart(run).padding(.horizontal, -10)
            }
        } else {
            next(goal)
        }
    }

    /// How the goal is reached, and what goes with that: so many days, or by when and who plans the steps.
    private var way: some View {
        VStack(spacing: 0) {
            WayPicker(daily: draft.run != nil, pick: go)
                .padding(.bottom, 16)
            if let days = draft.run {
                let done = run?.done.count ?? 0
                RunPicker(count: Binding(get: { days.count }, set: { draft.run?.count = $0 }), days: Binding(get: { days.on }, set: { draft.run?.on = $0 }),
                          done: done, ends: run != nil && days == begun.run ? run?.ends ?? today : days.ends(from: today, done: done), today: today,
                          writes: $counting)
                    .transition(.opacity)
            } else {
                GoalDetails(draft: $draft, today: today, focus: $focus, phone: true, calendar: $picking, part: .when, far: goal == nil)
                    .transition(.opacity)
                // (On iPad the switch stands at the foot, beside Save.)
                if aiOffered, road { PlanWithAI(isOn: planWithAI).padding(.top, 8) }
            }
        }
        .sensoryFeedback(.selection, trigger: draft.ai)
    }

    /// One way or the other, picked by hand.
    private func go(daily: Bool) {
        wayPicked = true
        // (On a small phone the keyboard goes: what belongs to that way would come up behind it.)
        if room < 300 { focus = nil }
        guard daily != (draft.run != nil) else { return }
        Haptics.select()
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
            draft.run = daily ? begun.run ?? GoalDraft.Days() : nil
            // (Its last day was when it was due: without its days there is no date, until one is picked.)
            if begun.run != nil { draft.due = daily ? begun.due : .noRush }
        }
    }

    /// iPad: the card on top at the left and its details beside it; what was done and what is next below, side by side
    /// (the web's sheet, unfolded).
    private var spread: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 28) {
                GoalCardShell(won: won) { face(.cover) }
                Group { if let goal, !edits { goingOn(goal) } else { details } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 24, leading: 24, bottom: 28, trailing: 28))
            if let goal, !edits, !daily, !won {
                done(goal)
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .background(.sheetBand)
                    .hairline(.top)
                    .hairline(.bottom)
                    .id("done")
            }
        }
    }

    private func section(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(.sheetBand)
            .hairline(.top)
    }

    private func face(_ mode: GoalFace.Mode, words: AnyView? = nil) -> some View {
        let model = GoalFaceModel(goal: goal, draft: draft, progress: progress, today: today, aiOffered: aiOffered, won: won, run: runFace)
        // (Where the title stands with the rest of its words, there is nothing but them while they are written; and it is written there alone.)
        let bare = words != nil && writes
        return GoalFace(model: model, mode: mode, title: $draft.title, titleFocus: $focus, onTitleReturn: { focus = .notes }, reads: !writes || edits && words == nil,
                        words: words, hasWeeks: !bare, counts: !bare, onToday: run.flatMap { run in edits || won ? nil : { tick(run, run.doneOn(today) == nil) } })
    }

    /// The days as they stand, or as they are being set up.
    private var runFace: RunFace? {
        guard let days = draft.run else { return nil }
        guard let run else { return RunFace(count: days.count, days: days.on, today: days.on.has(today) ? false : nil, ends: days.ends(from: today)) }
        var face = RunFace(run, today: today)
        face.count = max(days.count, face.done)
        return face
    }

    private func done(_ goal: Goal) -> some View {
        GoalDonePage(progress: progress, today: today)
    }

    private func next(_ goal: Goal) -> some View {
        GoalNextPage(
            goal: goal, ai: draft.ai, aiOffered: aiOffered, progress: progress, today: today, focus: $focus,
            onTurnOn: {
                guard AIConsent.shared.granted else { askingAI = .turnOn; return }
                draft.ai = true
                goals.update(goal.id, GoalPatch(ai: true))
            },
            onOpenTasks: {
                keep()
                onEnd(.openTasks)
            }
        )
    }

    /// Brings the notes or the step being written wholly into view (above the keyboard, the foot and a toast), moving the
    /// page no more than it takes. `wait`: for the keyboard or the toast to have taken its room.
    private func reveal(_ proxy: ScrollViewProxy, after wait: Duration) {
        Task {
            if wait > .zero { try? await Task.sleep(for: wait) }
            guard let field = focus, field != .title else { return }
            withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) { proxy.scrollTo(field) }
        }
    }

    // MARK: Bar and foot

    @ToolbarContentBuilder
    private var tools: some ToolbarContent {
        // (Each on a glass of its own, as in every other sheet.)
        if edits {
            ToolbarItem(placement: .topBarLeading) { cancel }
        } else if #available(iOS 26, *) {
            ToolbarItem(placement: .topBarTrailing) { if let goal { more(goal) } }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { leave }
        } else {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let goal { more(goal) }
                leave
            }
        }
    }

    /// Back to the goal as it was.
    private var cancel: some View {
        Button(tr("Cancel"), action: close)
            .tint(.ink)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("goal.cancel")
            .confirmationDialog(tr("Leave without saving?"), isPresented: $askDiscard, titleVisibility: .visible) {
                Button(tr("Discard changes"), role: .destructive) { edit(false) }
                Button(tr("Keep editing"), role: .cancel) {}
            }
    }

    /// To be changed, or to be looked at again, as it is kept.
    private func edit(_ on: Bool) {
        focus = nil
        counting = false
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
            let now = GoalDraft(goal, run: goalId.flatMap(tasks.run(ofGoal:)))
            (begun, draft, edits) = (now, now, on)
        }
    }

    @ViewBuilder
    private func more(_ goal: Goal) -> some View {
        Menu {
            Button(tr("Edit"), systemImage: "pencil") {
                Haptics.select()
                edit(true)
            }
            .accessibilityIdentifier("goal.edit")
            Button {
                keep()
                onEnd(.reach(goal))
            } label: {
                Label(goal.reached ? tr("Mark as not reached") : tr("Mark as reached"), systemImage: "checkmark")
            }
            // (which a check gives a button by itself)
            .accessibilityRemoveTraits(.isSelected)
            Divider()
            Button(role: .destructive) {
                Haptics.warning()
                askDelete = true
            } label: {
                DestructiveMenuLabel(tr("Delete goal"), systemImage: "trash")
            }
        } label: {
            ToolbarSign(symbol: Icon.more)
        }
        .accessibilityLabel(tr("More actions"))
        .accessibilityIdentifier("goal.more")
        .confirmationDialog(tr("Delete this goal?"), isPresented: $askDelete, titleVisibility: .visible) {
            Button(tr("Delete"), role: .destructive) {
                Haptics.remove()
                onEnd(.delete(goal))
            }
            Button(tr("Cancel"), role: .cancel) {}
        } message: {
            Text(tasks.run(ofGoal: goal.id) == nil ? tr("Its tasks stay.") : tr("Its days ahead go, the ones done stay."))
        }
    }

    private var leave: some View {
        CloseToolbarButton(action: close)
            .keyboardShortcut(.cancelAction)
            .accessibilityIdentifier("goal.close")
            .confirmationDialog(tr("Leave without saving?"), isPresented: $askDiscard, titleVisibility: .visible) {
                Button(tr("Discard changes"), role: .destructive) { onEnd(.closed) }
                Button(tr("Keep editing"), role: .cancel) {}
            }
    }

    /// iPhone: there is something to do at the foot: to keep what was written, or today's tick.
    private var footed: Bool { writes || counting || (daily && run?.due(today) != nil) || (daily && run?.doneOn(today) != nil) }

    /// iPhone: one button, as wide as the screen. What was written is kept; else the day is ticked right here.
    private var one: some View {
        Group {
            if counting {
                // (The figures' keyboard has no key of its own for that: here it is, where the thumb is.)
                Button(tr("Done|button")) { counting = false }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("run.done")
            } else if writes {
                Button(goal == nil && draft.run != nil ? tr("Start|goal") : tr("Save"), action: saveNow)
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(draft.cleanTitle.isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityIdentifier("goal.save")
            } else if let run, run.doneOn(today) == nil {
                Button(tr("Done for today")) { tick(run, true) }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("goal.today")
            } else if let run {
                Button { tick(run, false) } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark").font(.icon(13))
                        Text(tr("Done today"))
                    }
                }
                .buttonStyle(SecondaryButtonStyle(fill: true))
                .accessibilityRemoveTraits(.isSelected)
                .accessibilityIdentifier("goal.today")
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.elevated)
        .hairline(.top)
    }

    /// The next day of the run is ticked, or the last one opened again. With the last of them the goal is reached.
    private func tick(_ run: Run, _ on: Bool) {
        let last = tasks.tick(run, on, today: today)
        Haptics.ticked(on)
        guard last, let goal else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(560))
            if goals.goal(goal.id)?.reached == false { onEnd(.reach(goal)) }
        }
    }

    /// "Plan with ✦ AI" (where the server plans) and Save. When the words grow too large for one row, Save goes under.
    @ViewBuilder
    private var foot: some View {
        Group { if road { one } else { both } }
            // (The question about the AI is a sheet of glass right over it: the black button would show through.)
            .opacity(askingAI == nil ? 1 : 0)
            .animation(.easeOut(duration: Tokens.Motion.base), value: askingAI == nil)
    }

    private var both: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                aiSwitch.fixedSize()
                Spacer(minLength: 0)
                save
            }
            VStack(alignment: .leading, spacing: 12) {
                aiSwitch
                save.frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(.elevated)
        .hairline(.top)
    }

    @ViewBuilder
    private var aiSwitch: some View {
        if aiOffered, !(road && won), !daily {
            PlanWithAI(isOn: planWithAI, small: true)
        }
    }

    /// The switch's value; turning it on before the person allowed the AI asks first.
    private var planWithAI: Binding<Bool> {
        Binding(get: { draft.ai }, set: { on in
            if on, !AIConsent.shared.granted { askingAI = .aiSwitch } else { draft.ai = on }
        })
    }

    /// What asked for the AI: the switch at the foot, "Turn it on" on the next page, or a new goal the AI is to plan.
    private enum AskedAI: Identifiable {
        case aiSwitch, turnOn, saving
        var id: Self { self }
    }

    private var save: some View {
        Button(tr("Save"), action: saveNow)
            .buttonStyle(PrimaryButtonStyle(fill: false))
            .disabled(draft.cleanTitle.isEmpty)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityIdentifier("goal.save")
    }

    /// Close or Cancel (and Esc): what was written and not saved isn't thrown away by one touch.
    private func close() {
        guard !dirty else { return askDiscard = true }
        if edits { edit(false) } else { onEnd(.closed) }
    }

    /// Save (and ⌘↵): a new goal is kept and the sheet closes; one that was edited is there again, as it is now. Without a title, the
    /// title is where to write first.
    private func saveNow() {
        guard !draft.cleanTitle.isEmpty || goal != nil else {
            focus = .title
            return
        }
        // (The AI is to plan it, and the person hasn't been asked yet: here is where it is needed.)
        if draft.ai, draft.run == nil, goal?.ai != true, aiOffered, AIConsent.shared.unanswered {
            focus = nil
            askingAI = .saving
            return
        }
        finish()
    }

    private func finish() {
        guard let saved = keep() else { return }
        guard edits else { return onEnd(.saved(saved, isNew: goalId == nil)) }
        Haptics.success()
        edit(false)
    }

    /// Keeps what was written: the changes to a goal, or a new goal. Returns the goal.
    @discardableResult
    private func keep() -> Goal? {
        if let goal {
            // (Looked at, nothing of it was changed.)
            guard edits else { return goal }
            var patch = draft.patch(for: goal)
            if draft.run != nil, begun.run == nil, goal.ai { patch.ai = false }
            if let due = keepRun(of: goal, title: patch.title) { patch.due = due }
            if !patch.isEmpty { goals.update(goal.id, patch) }
            return goals.goal(goal.id) ?? goal
        }
        let title = draft.cleanTitle
        guard !title.isEmpty else { return nil }
        Haptics.add()
        guard let days = draft.run else { return goals.create(title: title, notes: draft.cleanNotes, due: draft.due.patch, ai: draft.ai) }
        let goal = goals.create(title: title, notes: draft.cleanNotes, due: .on(days.ends(from: today), .day))
        tasks.begin(title, goalId: goal.id, from: today, count: days.count, on: days.on)
        return goal
    }

    /// The days of a goal as they are set now: begun, changed or given up. When it is due then, if that changed.
    private func keepRun(of goal: Goal, title: String?) -> GoalPatch.Due? {
        if let title, let run { for task in run.open where task.title == goal.title { tasks.edit(task.id, TaskPatch(title: title)) } }
        guard draft.run != begun.run else { return nil }
        switch (draft.run, run) {
        case (let days?, nil):
            tasks.begin(title ?? goal.title, goalId: goal.id, from: today, count: days.count, on: days.on)
        case (let days?, let run?):
            tasks.change(run, count: days.count, on: days.on, today: today)
        case (nil, let run?):
            tasks.giveUp(run)
            return draft.due.patch
        case (nil, nil): return nil
        }
        return tasks.run(ofGoal: goal.id)?.ends.map { .on($0, .day) }
    }
}
