import SwiftUI

/// What is being written on an open goal, until Save (`GoalDraft` on the web).
struct GoalDraft: Equatable {
    var title: String
    var notes: String
    var due: GoalMath.Due
    var ai: Bool

    init(_ goal: Goal?) {
        title = goal?.title ?? ""
        notes = goal?.notes ?? ""
        due = goal.map(GoalMath.Due.init(of:)) ?? .noRush
        ai = goal?.ai ?? false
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
        if due != GoalMath.Due(of: goal) { patch.due = due.patch }
        if ai != goal.ai { patch.ai = ai }
        return patch
    }

    /// Something was written and not saved: the sheet doesn't close by a swipe then.
    func isDirty(for goal: Goal?) -> Bool {
        guard let goal else { return !cleanTitle.isEmpty || !cleanNotes.isEmpty || due.due != nil || ai }
        return !patch(for: goal).isEmpty
    }
}

/// A goal open: on iPhone a sheet as tall as the screen, on iPad a large sheet with the card on top. Its bar says Goal (or
/// New goal) and holds the menu (reached, delete) and Close; below, the face with the title to write in, what the goal
/// is about and by when; for a goal already kept, what was done and what is next. "Plan with ✦ AI" and Save stay at the
/// foot. Close leaves without saving, and asks first when something was written; a swipe down then does nothing. The way
/// to Tasks keeps what was written.
struct GoalSheet: View {
    /// How the sheet was left, for the page behind it.
    enum End {
        case closed
        case saved(Goal, isNew: Bool)
        case reach(Goal)
        case delete(Goal)
        case openTasks
    }

    let goalId: String?
    /// Opened from its weeks: scrolled to what was done.
    let toDone: Bool
    let onEnd: (End) -> Void

    @Environment(GoalStore.self) private var goals
    @Environment(TaskStore.self) private var tasks
    @Environment(TodayClock.self) private var clock
    @Environment(Toaster.self) private var toaster
    @Environment(\.narrowWindow) private var narrow
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft: GoalDraft
    @State private var askDelete = false
    /// Close pressed with something written and not saved.
    @State private var askDiscard = false
    /// The month to pick the day from is open.
    @State private var picking = false
    /// The sheet's width: iPad lays the goal out in two columns when there is room.
    @State private var width: CGFloat = 1000
    /// "Plan with ✦ AI" or "Turn it on" pressed before the person allowed the AI: the question comes first.
    @State private var askingAI: AskedAI?
    /// ↓ (a keyboard): what was done, brought into view.
    @State private var toDoneRequest: UUID?
    @FocusState private var focus: GoalSheetField?
    /// The room a toast takes at the bottom of the page: its height and the 20 points under it.
    @ScaledMetric(relativeTo: .footnote) private var toastRoom: CGFloat = 76

    init(goal: Goal?, toDone: Bool, onEnd: @escaping (End) -> Void) {
        goalId = goal?.id
        self.toDone = toDone
        self.onEnd = onEnd
        _draft = State(initialValue: GoalDraft(goal))
    }

    private var goal: Goal? { goals.goal(goalId) }
    private var today: DayKey { clock.today }
    private var aiOffered: Bool { AIOffer.shared.usage?.features?.goals != false }
    private var won: Bool { goal?.reached ?? false }
    private var progress: GoalMath.Progress {
        guard let goal else { return .none(today: today) }
        return GoalMath.goalProgress(goal, steps: tasks.tasks(ofGoal: goal.id), today: today)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    Group {
                        if narrow || width < 640 { column } else { spread }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                }
                .scrollDismissesKeyboard(.interactively)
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
                    if key == .escape { close() } else if key == .down { toDoneRequest = UUID() } else { saveNow() }
                }
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            }
            .background(.elevated)
            .safeAreaInset(edge: .bottom, spacing: 0) { foot }
            .navigationTitle(goal == nil ? "New goal" : "Goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { tools }
        }
        .modifier(ShakeToUndo(free: !askDelete && !askDiscard && !picking && askingAI == nil))
        .tint(.ink)
        .sheetSurface(.elevated)
        .interactiveDismissDisabled(draft.isDirty(for: goal))
        // Allowed: what asked carries on.
        .aiQuestion($askingAI) { asked in
            draft.ai = true
            if asked == .turnOn, let goal { goals.update(goal.id, GoalPatch(ai: true)) }
        }
        .task {
            // A new goal: the keyboard comes up for its title once the sheet is in place.
            guard goalId == nil else { return }
            try? await Task.sleep(for: .milliseconds(450))
            focus = .title
        }
        .onChange(of: draft.title) { _, title in
            if title.isLonger(than: Goal.titleMax) { draft.title = title.cut(to: Goal.titleMax) }
        }
        .onChange(of: draft.notes) { _, notes in
            if notes.isLonger(than: Goal.notesMax) { draft.notes = notes.cut(to: Goal.notesMax) }
        }
    }

    // MARK: Layouts

    /// iPhone (and a narrow iPad sheet): the face at the top, full width; the details; what was done; what is next.
    private var column: some View {
        VStack(spacing: 0) {
            if narrow {
                face(.flow)
                    .padding(EdgeInsets(top: 20, leading: 20, bottom: 12, trailing: 20))
                    .environment(\.goalInks, .of(won: won, dark: scheme == .dark))
                    .background { if won { GoalMaterial() } }
            } else {
                GoalCardShell(won: won) { face(.cover) }
                    .padding(.top, 24)
                    .padding(.bottom, 8)
            }
            GoalDetails(draft: $draft, today: today, focus: $focus, phone: narrow, calendar: $picking)
                .padding(EdgeInsets(top: 8, leading: 20, bottom: 24, trailing: 20))
            if let goal {
                section { done(goal) }
                    .id("done")
                section { next(goal) }
            }
        }
    }

    /// iPad: the card on top at the left and its details beside it; what was done and what is next below, side by side
    /// (the web's sheet, unfolded).
    private var spread: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 28) {
                GoalCardShell(won: won) { face(.cover) }
                GoalDetails(draft: $draft, today: today, focus: $focus, phone: false, calendar: $picking)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: 24, leading: 24, bottom: 28, trailing: 28))
            if let goal {
                HStack(alignment: .top, spacing: 0) {
                    done(goal)
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .id("done")
                    Rectangle().fill(.line).frame(width: 1)
                    next(goal)
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .background(.sheetBand)
                .hairline(.top)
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

    private func face(_ mode: GoalFace.Mode) -> some View {
        let model = GoalFaceModel(goal: goal, draft: draft, progress: progress, today: today, aiOffered: aiOffered, won: won)
        return GoalFace(model: model, mode: mode, title: $draft.title, titleFocus: $focus) { focus = .notes }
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
        ToolbarItemGroup(placement: .topBarTrailing) {
            if let goal {
                Menu {
                    Button {
                        keep()
                        onEnd(.reach(goal))
                    } label: {
                        Label(goal.reached ? "Mark as not reached" : "Mark as reached", systemImage: "checkmark")
                    }
                    Divider()
                    Button(role: .destructive) {
                        Haptics.warning()
                        askDelete = true
                    } label: {
                        DestructiveMenuLabel("Delete goal", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: Icon.more)
                }
                .accessibilityLabel("More actions")
                .accessibilityIdentifier("goal.more")
                .confirmationDialog("Delete this goal?", isPresented: $askDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        Haptics.remove()
                        onEnd(.delete(goal))
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Its tasks stay.")
                }
            }
            CloseToolbarButton(action: close)
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("goal.close")
                .confirmationDialog("Leave without saving?", isPresented: $askDiscard, titleVisibility: .visible) {
                    Button("Discard changes", role: .destructive) { onEnd(.closed) }
                    Button("Keep editing", role: .cancel) {}
                }
        }
    }

    /// "Plan with ✦ AI" (where the server plans) and Save. When the words grow too large for one row, Save goes under.
    private var foot: some View {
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
        if aiOffered {
            Toggle(isOn: planWithAI) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Plan with").foregroundStyle(.ink2)
                    Spark(size: 12).foregroundStyle(.ink)
                    Text("AI").fontWeight(.semibold).foregroundStyle(.ink)
                }
                .type(Tokens.Typography.footnote, weight: .medium)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Plan with AI")
            }
            .appSwitch()
            .accessibilityHint("Each week, AI suggests small steps for this goal in Tasks.")
            .accessibilityIdentifier("goal.ai")
        }
    }

    /// The switch's value; turning it on before the person allowed the AI asks first.
    private var planWithAI: Binding<Bool> {
        Binding(get: { draft.ai }, set: { on in
            if on, !AIConsent.shared.granted { askingAI = .aiSwitch } else { draft.ai = on }
        })
    }

    /// What asked for the AI: the switch at the foot, or "Turn it on" on the next page.
    private enum AskedAI: Identifiable {
        case aiSwitch, turnOn
        var id: Self { self }
    }

    private var save: some View {
        Button("Save", action: saveNow)
            .buttonStyle(PrimaryButtonStyle(fill: false))
            .disabled(draft.cleanTitle.isEmpty)
            .keyboardShortcut(.return, modifiers: .command)
            .accessibilityIdentifier("goal.save")
    }

    /// Close (and Esc): what was written and not saved isn't thrown away by one touch.
    private func close() {
        guard draft.isDirty(for: goal) else { return onEnd(.closed) }
        askDiscard = true
    }

    /// Save (and ⌘↵): keeps the goal and closes the sheet. Without a title, the title is where to write first.
    private func saveNow() {
        guard let saved = keep() else {
            focus = .title
            return
        }
        onEnd(.saved(saved, isNew: goalId == nil))
    }

    /// Keeps what was written: the changes to a goal, or a new goal. Returns the goal.
    @discardableResult
    private func keep() -> Goal? {
        if let goal {
            let patch = draft.patch(for: goal)
            if !patch.isEmpty { goals.update(goal.id, patch) }
            return goals.goal(goal.id) ?? goal
        }
        let title = draft.cleanTitle
        guard !title.isEmpty else { return nil }
        Haptics.add()
        return goals.create(title: title, notes: draft.cleanNotes, due: draft.due.patch, ai: draft.ai)
    }
}
