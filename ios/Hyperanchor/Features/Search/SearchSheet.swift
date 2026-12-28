import SwiftUI

/// Any task, on whatever day, by its words (the web's `SearchPalette`): what is at hand is there with the first letter, and what the
/// server finds among all the others comes to it. Day by day, today and the days ahead first. A tap leads to the task in its day.
struct SearchSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(TaskStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(TodayClock.self) private var clock
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var found: Found?
    @FocusState private var writes: Bool

    struct Found: Equatable {
        var query: String
        var tasks: [TaskItem]
        /// The server has answered; or it couldn't be asked.
        var whole = false, alone = false
    }

    private var query: String { String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                field
                Button(tr("Cancel")) { dismiss() }
                    .buttonStyle(QuietButtonStyle())
                    .fixedSize()
                    .accessibilityIdentifier("search.cancel")
            }
            .padding(EdgeInsets(top: 16, leading: 16, bottom: 4, trailing: 4))
            results
        }
        .background(.surface)
        .sheetSurface(.surface)
        .tint(.ink)
        .task(id: query) { await look() }
        .task {
            // (Once the sheet stands: a keyboard that comes up along with it makes it jump.)
            try? await Task.sleep(for: .milliseconds(280))
            writes = true
        }
    }

    private var field: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").font(.icon(15)).foregroundStyle(.ink3).accessibilityHidden(true)
            TextField(tr("Search all tasks"), text: $words, prompt: Text(tr("Search all tasks")).foregroundStyle(Color.ink3))
                .font(.token(Tokens.Typography.callout))
                .foregroundStyle(.ink)
                .focused($writes)
                .submitLabel(.return)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier("search.field")
            if !words.isEmpty {
                Button { words = "" } label: { Image(systemName: "xmark").font(.icon(11)).foregroundStyle(.ink3).frame(width: 30, height: 44).contentShape(Rectangle()) }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel(tr("Clear"))
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, words.isEmpty ? 15 : 5)
        .frame(minHeight: 44)
        .background(.press, in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { writes = true }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    @ViewBuilder
    private var results: some View {
        if let found, !found.tasks.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: TaskCard.gap) {
                    ForEach(days(found.tasks), id: \.day) { group in
                        name(of: group.day)
                            .padding(.leading, 12)
                            .padding(.top, 14)
                        ForEach(group.tasks) { task in
                            Button { open(task) } label: { FoundTask(task: task, query: found.query) }
                                .buttonStyle(PressableStyle())
                                .accessibilityIdentifier("search.found")
                        }
                    }
                    if found.alone { said(tr("You’re offline: only what is on this device was searched.")).padding(.top, 16) }
                }
                .padding(.horizontal, TaskCard.margin)
                .padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.immediately)
            .scrollIndicators(.hidden)
        } else {
            Group {
                if let found, found.whole || found.alone {
                    said(found.alone ? tr("Nothing on this device. You’re offline, so the rest wasn’t searched.") : tr("No tasks match “{query}”.", ["query": found.query]))
                } else if query.isEmpty {
                    said(tr("Find any task by its words, on any day."))
                }
            }
            .padding(.top, 40)
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .contentShape(Rectangle())
            .onTapGesture { writes = false }
        }
    }

    private func said(_ words: String) -> some View {
        Text(words)
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(.ink3)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
    }

    private func open(_ task: TaskItem) {
        Haptics.select()
        dismiss()
        let task = store.task(task.id) ?? task
        router.open(task)
        // (Its day may only be on its way: the list lets go of what it doesn't have yet, and is told again once it does.)
        Task { [store, router] in
            await store.load(task.date.startOfWeek...task.date.startOfWeek.adding(days: 6))
            try? await Task.sleep(for: .milliseconds(420))
            if router.tab == .day, router.selected == task.date, router.selectedTask == nil { router.selectedTask = task.id }
        }
    }

    // MARK: Looking

    private func look() async {
        let query = query
        guard !query.isEmpty else { return found = nil }
        let near = Self.order(store.tasks.values.filter { Self.matches($0, query) }, today: clock.today)
        // (What stands there from the word before stays until there is something else to show.)
        if !near.isEmpty || found == nil { found = Found(query: query, tasks: near) }
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        do {
            let far = try await model.session.backend.searchTasks(query, today: clock.today)
            guard !Task.isCancelled else { return }
            // (What is changed here and not sent yet counts as it is here; what was deleted here is gone.)
            let more = far.filter { store.task($0.id) == nil && !store.knows($0.date...$0.date) }
            found = Found(query: query, tasks: Self.order(near + more, today: clock.today), whole: true)
        } catch {
            guard !Task.isCancelled else { return }
            found = Found(query: query, tasks: near, alone: true)
        }
    }

    static func matches(_ task: TaskItem, _ query: String) -> Bool {
        ([task.title, task.notes] + (task.parts?.map(\.title) ?? [])).contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Today and the days ahead, the soonest first; then the days gone by, the latest first. Of a task that repeats the nearest one stands
    /// for all of them.
    static func order(_ tasks: [TaskItem], today: DayKey) -> [TaskItem] {
        var runs: Set<String> = []
        return tasks.sorted { a, b in
            if (a.date >= today) != (b.date >= today) { return a.date >= today }
            if a.date != b.date { return a.date >= today ? a.date < b.date : a.date > b.date }
            return a.done == b.done ? TaskSorting.addedBefore(a, b) : !a.done
        }.filter { task in Run.Mark(task.id).map { runs.insert($0.run).inserted } ?? true }
    }

    private func days(_ tasks: [TaskItem]) -> [(day: DayKey, tasks: [TaskItem])] {
        tasks.reduce(into: []) { out, task in
            if out.last?.day == task.date { out[out.count - 1].tasks.append(task) } else { out.append((task.date, [task])) }
        }
    }

    private func name(of day: DayKey) -> some View {
        let date = Dates.medium(day) + Dates.otherYear(day, today: clock.today), near = Dates.relative(day, today: clock.today)
        return PartName(name: near ?? date, note: near == nil ? nil : date)
    }
}

/// A task that was found, as a card like any other: the words looked for stand out in it; where they are in its notes or in a part of it,
/// those stand under its title.
private struct FoundTask: View {
    let task: TaskItem
    let query: String
    @Environment(GoalStore.self) private var goals

    var body: some View {
        let under = [task.notes] + (task.parts?.map(\.title) ?? [])
        let inside = task.title.range(of: query, options: Self.loose) == nil ? under.first { $0.range(of: query, options: Self.loose) != nil } : nil
        HStack(spacing: 0) {
            CheckCircle(checked: task.done, size: TaskCard.box)
                .frame(width: TaskCard.column, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(marked(task.title, task.done ? .ink3 : .ink)).font(.token(Tokens.Typography.callout)).lineLimit(1)
                if let inside { Text(marked(inside.onOneLine, .ink3)).font(.token(Tokens.Typography.footnote)).lineLimit(1) }
            }
            Spacer(minLength: 10)
            if let goal = goals.goal(task.goalId) {
                Text(goal.title).font(.token(Tokens.Typography.footnote)).foregroundStyle(.ink3).lineLimit(1).frame(maxWidth: 110, alignment: .trailing).fixedSize(horizontal: true, vertical: false)
            } else if Run.Mark(task.id) != nil {
                Image(systemName: "repeat").font(.icon(11)).foregroundStyle(.ink3).accessibilityLabel(tr("Repeats"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: TaskCard.line)
        .background { TaskCardFace(done: task.done, picked: false) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private static let loose: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]

    private func marked(_ text: String, _ ink: Color) -> AttributedString {
        var out = AttributedString(text)
        out.foregroundColor = ink
        if let at = out.range(of: query, options: Self.loose) {
            out[at].foregroundColor = .ink
            out[at].inlinePresentationIntent = .stronglyEmphasized
        }
        return out
    }
}
