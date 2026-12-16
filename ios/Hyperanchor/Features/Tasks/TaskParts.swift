import SwiftUI

// A big task's parts, inside its row (the web's TaskParts). Claude's offer first: "Split into 4" beside the task's
// words, dashed like every suggestion, with the spark that marks what Claude did. A tap shows the parts inside the
// task, each with its size; Split makes them the task's parts, Not now takes the offer away for good. Once split, each
// part has its own box and size, the task's box is drawn round as they get done, and the count beside the words folds
// them away and back. On iPhone and iPad alike a part answers to a tap (its box, its words once the task is picked),
// to a long press (its menu) and, while the task is picked, to × at its end.

/// Beside a task's words: how many of its parts are done (it folds them away and back), or Claude's offer to split it.
struct PartsChip: View {
    let task: TaskItem
    let open: Bool
    /// A narrow card (Week): the count alone, a little smaller; the offer waits for the day's list.
    var compact = false
    let toggle: () -> Void

    var body: some View {
        if let parts = task.parts, !parts.isEmpty {
            let got = parts.filter(\.done).count
            let of = parts.count
            Button(action: toggle) {
                HStack(spacing: 5) {
                    Text(verbatim: "\(got) of \(of)")
                        .monospacedDigit()
                    Image(systemName: "chevron.down")
                        .font(.system(size: compact ? 7 : 8, weight: .semibold))
                        .rotationEffect(.degrees(open ? 0 : -90))
                }
                .font(.token(compact ? Tokens.Typography.caption : Tokens.Typography.footnote))
                .foregroundStyle(.ink3)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 6)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .padding(.horizontal, -6)
            .padding(.vertical, -12)
            .accessibilityLabel("\(got) of \(of) \(of == 1 ? "part" : "parts") done")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityHint(open ? "Hide the parts" : "Show the parts")
            .accessibilityIdentifier("parts.chip")
        } else if !compact, let offer = task.offer {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            Button(action: toggle) {
                HStack(spacing: 5) {
                    Image(systemName: "sparkle")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.ink)
                    Text("Split into \(offer.count)")
                }
                .font(.token(Tokens.Typography.footnote, weight: .medium))
                .foregroundStyle(open ? Color.ink : Color.ink2)
                .lineLimit(1)
                .fixedSize()
                .padding(.leading, 6)
                .padding(.trailing, 9)
                .frame(height: 24)
                .background(open ? Color.surface3 : Color.clear, in: shape)
                .overlay {
                    if !open { shape.strokeBorder(Color.ink4, style: StrokeStyle(lineWidth: 1, dash: [3, 2.5])) }
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressableStyle())
            .padding(.vertical, -10)
            .accessibilityLabel("Claude suggests splitting “\(task.title)” into \(offer.count) parts")
            .accessibilityValue(open ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("parts.offer")
        }
    }
}

/// Under a task's words, inside its row: the parts Claude offers (with Split and Not now), or the task's own parts, and
/// the line a new part is written on.
struct DayPartsList: View {
    let task: TaskItem
    /// The task is picked: a part's words open in a field at a tap, and × takes a part out.
    let picked: Bool
    let editor: ListEditor
    var focus: FocusState<TaskField?>.Binding
    let actions: TaskActions
    /// The room at the row's end that the task's ⋯ takes: a part's × sits there.
    let trailing: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let parts = task.parts, !parts.isEmpty {
                ForEach(parts) { part in
                    PartRow(task: task, part: part, picked: picked, editor: editor, focus: focus, actions: actions, trailing: trailing)
                }
            } else if let offer = task.offer {
                ForEach(offer.indices, id: \.self) { i in
                    OfferRow(part: offer[i], trailing: trailing)
                }
            }
            if editor.writingPart == task.id, (task.parts?.count ?? 0) < Parts.partsMax {
                NewPartRow(task: task, editor: editor, focus: focus, actions: actions, trailing: trailing)
            }
            if task.offer != nil {
                HStack(spacing: 4) {
                    Button("Split") {
                        withAnimation(TaskActions.motion(Motion.out())) { actions.store.takeSplit(task.id) }
                    }
                    .buttonStyle(SmallPrimaryStyle())
                    .accessibilityIdentifier("offer.split")
                    Button("Not now") {
                        let notice = withAnimation(TaskActions.motion(Motion.out())) { actions.store.keepWhole(task.id) }
                        actions.show(notice)
                    }
                    .buttonStyle(SmallPlainStyle())
                    .accessibilityIdentifier("offer.keep")
                }
                .padding(.leading, 6)
                .padding(.top, 2)
            }
        }
        .padding(.bottom, 8)
    }
}

/// A part Claude offers: its box dashed (it isn't a part yet), its words and its size.
private struct OfferRow: View {
    let part: SplitPart
    let trailing: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            DashedBox(size: 16)
            Text(part.title)
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            SizeTag(size: part.size)
                .padding(.horizontal, 6)
        }
        .padding(.leading, 6)
        .padding(.trailing, trailing)
        .frame(minHeight: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(part.title), \(Sizes.name(part.size))")
    }
}

/// One of a task's parts: its box, its words and its size. On a picked task a tap on the words edits them (cleared, the
/// part goes) and × takes the part out; on a task not picked yet the first tap picks the task, as on its words.
private struct PartRow: View {
    let task: TaskItem
    let part: TaskPart
    let picked: Bool
    let editor: ListEditor
    var focus: FocusState<TaskField?>.Binding
    let actions: TaskActions
    let trailing: CGFloat

    @Environment(Router.self) private var router
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 6) {
            Button(action: tick) {
                CheckCircle(checked: part.done, size: 16)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-14)
            .sensoryFeedback(trigger: part.done) { _, done in done ? .impact(flexibility: .soft, intensity: 0.7) : .selection }
            .accessibilityLabel(part.done ? "Mark “\(part.title)” as open" : "Mark “\(part.title)” as done")
            .accessibilityValue(part.done ? "Done" : "Open")
            .accessibilityIdentifier("part.box.\(part.title)")
            if editor.editingPart == part.id {
                PartField(initial: part.title, label: "Part", placeholder: nil, field: .part(part.id), keepOpen: false, focus: focus) { title, _ in
                    editor.stopEditingPart()
                    if title.isEmpty {
                        takeOut()
                    } else if title != part.title {
                        actions.store.setParts(task.id, changed { $0.title = title }, undone: "Edit undone")
                    }
                } cancel: {
                    editor.stopEditingPart()
                }
            } else {
                Button(action: tapWords) {
                    Text(part.title)
                        .font(.token(Tokens.Typography.body))
                        .foregroundStyle(part.done ? .ink3 : .ink)
                        .lineLimit(picked ? nil : typeSize.isAccessibilitySize ? 3 : 1)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                        .contentShape(Rectangle())
                        .animation(Motion.out(Tokens.Motion.base), value: part.done)
                }
                .buttonStyle(PressableStyle())
                .accessibilityLabel(picked ? "Edit “\(part.title)”" : part.title)
                .accessibilityIdentifier("part.\(part.title)")
            }
            if part.size != nil || picked {
                SizeButton(size: part.size, done: part.done) { size in
                    actions.store.setParts(task.id, changed { $0.size = size }, undone: "Size change undone")
                }
            }
            // × where the task's ⋯ is.
            ZStack {
                if picked {
                    Button(action: takeOut) {
                        Image(systemName: Icon.close)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.ink3)
                            .frame(width: 44, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityLabel("Remove “\(part.title)”")
                }
            }
            .frame(width: trailing)
        }
        .padding(.leading, 6)
        .frame(minHeight: 36)
        .contentShape(Rectangle())
        .contextMenu { menu }
    }

    @ViewBuilder
    private var menu: some View {
        Button(part.done ? "Mark as open" : "Mark as done", systemImage: part.done ? "square" : "checkmark.square", action: tick)
        Button("Edit", systemImage: "pencil") {
            router.selectedTask = task.id
            editor.editPart(part, store: actions.store, focus: focus)
        }
        Menu {
            SizeChoices(current: part.size) { size in
                actions.store.setParts(task.id, changed { $0.size = size }, undone: "Size change undone")
            }
        } label: {
            Label("How big is it?", systemImage: "ruler")
        }
        Divider()
        Button("Remove", systemImage: "trash", role: .destructive, action: takeOut)
    }

    /// The task's parts with this one changed.
    private func changed(_ change: (inout TaskPart) -> Void) -> [TaskPart] {
        (task.parts ?? []).map { p in
            guard p.id == part.id else { return p }
            var q = p
            change(&q)
            return q
        }
    }

    /// Ticks the part (or opens it again). The last one ticks the task, which stays a moment while its box fills, then
    /// travels into Done; opening a part of a finished task sends the task back up.
    private func tick() {
        router.selectedTask = task.id
        let next = changed { $0.done.toggle() }
        let finishing = !task.done && next.allSatisfy(\.done)
        let undone = part.done ? "“\(part.title)” is done again" : "“\(part.title)” is open again"
        if finishing {
            editor.settle(task.id)
            actions.store.setParts(task.id, next, undone: undone)
        } else {
            withAnimation(TaskActions.motion(Motion.travel)) {
                _ = actions.store.setParts(task.id, next, undone: undone)
            }
        }
    }

    private func tapWords() {
        if picked {
            editor.editPart(part, store: actions.store, focus: focus)
        } else {
            if focus.wrappedValue != nil { focus.wrappedValue = nil }
            router.selectedTask = task.id
        }
    }

    private func takeOut() {
        let rest = (task.parts ?? []).filter { $0.id != part.id }
        let notice = withAnimation(TaskActions.motion(Motion.out())) {
            actions.store.setParts(task.id, rest, undone: "Part brought back", toast: "Part removed")
        }
        actions.show(notice)
    }
}

/// The line a new part is written on: Return adds it and starts the next; Return on an empty line, or Esc, closes it.
/// The last part a task can have closes it too: there is no line for another.
private struct NewPartRow: View {
    let task: TaskItem
    let editor: ListEditor
    var focus: FocusState<TaskField?>.Binding
    let actions: TaskActions
    let trailing: CGFloat

    var body: some View {
        let count = task.parts?.count ?? 0
        HStack(spacing: 6) {
            DashedBox(size: 16, fill: false)
            PartField(initial: "", label: "New part of “\(task.title)”", placeholder: count > 0 ? "Next part" : "First part",
                      field: .newPart(task.id), keepOpen: count < Parts.partsMax - 1, focus: focus) { title, more in
                if !title.isEmpty, let current = actions.store.task(task.id) {
                    withAnimation(TaskActions.motion(Motion.out())) {
                        _ = actions.store.setParts(task.id, (current.parts ?? []) + [TaskPart(title: title)], undone: "Part removed")
                    }
                }
                if title.isEmpty || !more { editor.stopWritingPart() }
            } cancel: {
                editor.stopWritingPart()
            }
        }
        .padding(.leading, 6)
        .padding(.trailing, trailing)
        .frame(minHeight: 36)
    }
}

/// A part's words being written. Return keeps them (`more`: the line stays for the next one), and so does leaving the
/// field; Esc drops them.
struct PartField: View {
    let initial: String
    let label: String
    let placeholder: String?
    let field: TaskField
    /// Return clears the field for the next part rather than closing it.
    let keepOpen: Bool
    var focus: FocusState<TaskField?>.Binding
    let done: (_ title: String, _ more: Bool) -> Void
    let cancel: () -> Void

    @State private var text: String
    /// Return or Esc has already answered: losing the keyboard right after says nothing more.
    @State private var settled = false
    /// Return on a line that stays open: the keyboard is given back to it a moment later.
    @State private var refocusing = false

    init(initial: String, label: String, placeholder: String?, field: TaskField, keepOpen: Bool, focus: FocusState<TaskField?>.Binding,
         done: @escaping (_ title: String, _ more: Bool) -> Void, cancel: @escaping () -> Void) {
        self.initial = initial
        self.label = label
        self.placeholder = placeholder
        self.field = field
        self.keepOpen = keepOpen
        self.focus = focus
        self.done = done
        self.cancel = cancel
        _text = State(initialValue: initial)
    }

    var body: some View {
        TextField(label, text: $text, prompt: prompt)
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(.ink)
            .focused(focus, equals: field)
            .submitLabel(keepOpen ? .next : .done)
            .onSubmit(submit)
            .onKeyPress(.escape) {
                settled = true
                cancel()
                focus.wrappedValue = nil
                return .handled
            }
            .onChange(of: text) { _, t in if t.count > Parts.titleMax { text = String(t.prefix(Parts.titleMax)) } }
            .onChange(of: focus.wrappedValue) { old, new in
                guard old == field, new != field, !settled, !refocusing else { return }
                settled = true
                done(clean, false)
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
    }

    private var prompt: Text? {
        guard let placeholder else { return nil }
        return Text(placeholder).foregroundStyle(Color.ink3)
    }

    private var identifier: String {
        if case .newPart = field { return "part.new" }
        return "part.field"
    }

    private var clean: String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func submit() {
        let title = clean
        if keepOpen, !title.isEmpty {
            text = ""
            refocusing = true
            done(title, true)
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                focus.wrappedValue = field
                refocusing = false
            }
            return
        }
        settled = true
        done(title, false)
    }
}

/// A box drawn dashed: a part that isn't one yet (Claude's offer, or the line a new one is written on).
struct DashedBox: View {
    var size: CGFloat = 16
    var fill = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size <= 14 ? 3.25 : 4.25, style: .continuous)
        ZStack {
            if fill { shape.fill(Color.surface) }
            shape.strokeBorder(Color.checkRing, style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2.5]))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The web's small primary button (Split): black, white words, 13 points, answering in 44.
struct SmallPrimaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.token(Tokens.Typography.footnote, weight: .semibold))
            .foregroundStyle(.onPrimary)
            .padding(.horizontal, 13)
            .frame(minHeight: 28)
            .background(.primaryFill, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// The web's small plain button (Not now): words only, a shade under the finger.
struct SmallPlainStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(.ink2)
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .background(configuration.isPressed ? Color.surface3 : Color.clear, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// On Week's cards and rows: a task's parts as short lines under its words, each with its own box (ticked there too;
/// the last one ticks the task). A long press offers the part's menu.
struct PartLines: View {
    let task: TaskItem
    var box: CGFloat = 14
    var font: TypeStep = Tokens.Typography.footnote

    @Environment(TaskStore.self) private var store
    @Environment(Toaster.self) private var toaster
    @Environment(TodayClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(task.parts ?? []) { part in
                HStack(alignment: .top, spacing: 8) {
                    Button { tick(part) } label: {
                        CheckCircle(checked: part.done, size: box)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(-(44 - box) / 2)
                    .padding(.top, 2)
                    .accessibilityLabel(part.done ? "Mark “\(part.title)” as open" : "Mark “\(part.title)” as done")
                    .accessibilityValue(part.done ? "Done" : "Open")
                    Text(CalmHyphens.apply(part.title))
                        .font(.token(font))
                        .foregroundStyle(part.done ? .ink3 : .ink)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .animation(Motion.out(Tokens.Motion.base), value: part.done)
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .contextMenu {
                    Button(part.done ? "Mark as open" : "Mark as done", systemImage: part.done ? "square" : "checkmark.square") { tick(part) }
                    Divider()
                    Button("Remove", systemImage: "trash", role: .destructive) { remove(part) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Parts of “\(task.title)”")
    }

    private func tick(_ part: TaskPart) {
        let next = (task.parts ?? []).map { p -> TaskPart in
            guard p.id == part.id else { return p }
            var q = p
            q.done.toggle()
            return q
        }
        let undone = part.done ? "“\(part.title)” is done again" : "“\(part.title)” is open again"
        withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
            _ = store.setParts(task.id, next, undone: undone)
        }
    }

    private func remove(_ part: TaskPart) {
        let rest = (task.parts ?? []).filter { $0.id != part.id }
        let notice = withAnimation(Motion.choose(Motion.settle, reduceMotion: reduceMotion)) {
            store.setParts(task.id, rest, undone: "Part brought back", toast: "Part removed")
        }
        TaskActions(store: store, toaster: toaster, today: clock.today).show(notice)
    }
}
