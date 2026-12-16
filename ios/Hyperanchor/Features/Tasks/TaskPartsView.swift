import SwiftUI
import UIKit

// A big task's parts, inside its card (the web's TaskParts.tsx). Claude's offer first: "Split into 4" beside the task's
// words, dashed like every suggestion, with the spark that marks what Claude did. A tap shows the parts inside the task,
// each with its size; Split makes them the task's parts, Not now takes the offer away for good. Once split, each part has
// its own box and size, the task's box is drawn round as they get done, and the count beside the words folds them away
// and back. On the week's cards the parts fold out under the card's words, one short line each (the offer waits for the
// day's list, where there is room for it).

/// What a task's parts can do, wherever it is listed: the store's changes, with the web's toasts and Undo, and the way
/// the list lets a task that ticks itself (its last part done) stay a moment before it goes down to what's done.
@MainActor
struct PartsWork {
    let store: TaskStore
    let toaster: Toaster
    /// The task is about to tick itself: it stays where it is a moment, as a ticked task does, then travels.
    var hold: (String) -> Void = { _ in }

    func toggle(_ task: TaskItem, _ part: TaskPart) {
        run(task, next: task.parts?.map { $0.id == part.id ? TaskPart(id: $0.id, title: $0.title, size: $0.size, done: !$0.done) : $0 }) {
            store.togglePart(task.id, part: part.id)
        }
    }

    func rename(_ task: TaskItem, _ part: TaskPart, to words: String) {
        let title = Parts.clean(words)
        run(task, next: title.isEmpty ? task.parts?.filter { $0.id != part.id } : task.parts) {
            store.renamePart(task.id, part: part.id, to: words)
        }
    }

    func size(_ task: TaskItem, _ part: TaskPart, _ size: TaskSize) {
        guard part.size != size else { return }
        run(task, next: task.parts) { store.sizePart(task.id, part: part.id, size) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func remove(_ task: TaskItem, _ part: TaskPart) {
        run(task, next: task.parts?.filter { $0.id != part.id }) { store.removePart(task.id, part: part.id) }
    }

    func add(_ task: TaskItem, words: String) {
        run(task, next: nil) { store.addPart(task.id, words: words) }
    }

    func split(_ task: TaskItem) {
        withAnimation(TaskActions.motion(Motion.settle)) { store.split(task.id) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func keepWhole(_ task: TaskItem) {
        let notice = withAnimation(TaskActions.motion(Motion.settle)) { store.keepWhole(task.id) }
        show(notice)
    }

    /// A change to the parts. Where it finishes the task (`next` all done) the task stays a moment, then goes down.
    private func run(_ task: TaskItem, next: [TaskPart]?, _ change: () -> TaskStore.PartsOutcome) {
        if !task.done, let next, !next.isEmpty, next.allSatisfy(\.done) { hold(task.id) }
        let outcome = withAnimation(TaskActions.motion(Motion.settle)) { change() }
        if outcome.finished { UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.8) }
        show(outcome.notice)
    }

    private func show(_ notice: TaskStore.Notice?) {
        guard let notice else { return }
        guard let step = notice.undo else { return toaster.show(notice.message) }
        toaster.show(notice.message, action: "Undo") { [store] in
            withAnimation(TaskActions.motion(Motion.settle)) { _ = store.undo(step) }
        }
    }
}

/// Whether a task's parts start out unfolded: in the day's list a task under way shows them and a finished one folds them
/// away; on the week's cards they wait to be unfolded (the web's `useParts`).
enum PartsFold {
    static func starts(_ task: TaskItem, card: Bool) -> Bool { !card && task.parts != nil && !task.done }

    /// The list is out: unfolded (or a part being written) and there is something to show.
    static func shows(_ task: TaskItem, unfolded: Bool, writing: Bool, card: Bool) -> Bool {
        (unfolded || writing) && (task.parts != nil || writing || (!card && Parts.offer(task) != nil))
    }
}

// MARK: - The chip beside the words

/// Beside a task's words: Claude's offer to split it, or how many of its parts are done (a tap folds them away and back).
/// It sits inside the row's words, so it answers a tap of its own (as the goal's name does) and VoiceOver reaches it
/// through the row's actions.
struct PartsChip: View {
    let task: TaskItem
    let open: Bool
    var card = false
    let toggle: () -> Void

    var body: some View {
        if let parts = task.parts {
            let (got, of) = Parts.tally(parts)
            HStack(spacing: 5) {
                Text(verbatim: "\(got) of \(of)")
                Image(systemName: "chevron.down")
                    .font(.system(size: card ? 8 : 9, weight: .semibold))
                    .rotationEffect(.degrees(open ? 0 : -90))
            }
            .font(.token(card ? Tokens.Typography.caption : Tokens.Typography.footnote))
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .padding(.horizontal, card ? 4 : 6)
            .frame(height: card ? 22 : 24)
            .fixedSize()
            .contentShape(Rectangle().inset(by: -10))
            .onTapGesture(perform: toggle)
            .help(open ? "Hide the parts" : "Show the parts")
            .accessibilityLabel(of == 1 ? "\(got) of \(of) part done" : "\(got) of \(of) parts done")
            .accessibilityIdentifier("task.partsCount")
        } else if let offer = Parts.offer(task), !card {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            HStack(spacing: 5) {
                Image(systemName: Icon.agent)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.ink)
                Text("Split into \(offer.count)")
            }
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(open ? .ink : .ink2)
            .padding(.leading, 6)
            .padding(.trailing, 9)
            .frame(height: 24)
            .background { if open { shape.fill(.surface3) } }
            .overlay { if !open { shape.strokeBorder(.ink4, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])) } }
            .fixedSize()
            .contentShape(Rectangle().inset(by: -10))
            .onTapGesture(perform: toggle)
            .accessibilityLabel(offer.count == 1 ? "Claude suggests splitting “\(task.title)” into \(offer.count) part"
                                                 : "Claude suggests splitting “\(task.title)” into \(offer.count) parts")
            .accessibilityIdentifier("task.splitOffer")
        }
    }

    /// Whether a task shows a chip at all.
    static func shows(_ task: TaskItem, card: Bool) -> Bool { task.parts != nil || (!card && Parts.offer(task) != nil) }
}

// MARK: - The list under the words

/// Under a task's words, inside its card: the parts Claude offers (with Split and Not now), or the task's own parts, and
/// the line a new part is written on. `inset` puts the parts' boxes a little in from the task's words.
struct PartsList: View {
    let task: TaskItem
    let selected: Bool
    var card = false
    /// From the card's leading edge to the parts' boxes.
    var inset: CGFloat = 48
    let work: PartsWork

    @Environment(Router.self) private var router
    @FocusState private var field: Field?

    enum Field: Hashable {
        case part(String)
        case new
    }

    var body: some View {
        let offer = card ? nil : Parts.offer(task)
        let writing = router.writingPart == task.id
        VStack(alignment: .leading, spacing: 0) {
            if let parts = task.parts {
                ForEach(parts) { part in
                    PartRow(task: task, part: part, selected: selected, card: card, field: $field, work: work)
                }
            } else if let offer {
                ForEach(offer.indices, id: \.self) { i in OfferRow(part: offer[i]) }
            }
            if writing, (task.parts?.count ?? 0) < Parts.most {
                NewPartRow(task: task, card: card, field: $field, work: work)
            }
            if offer != nil, task.parts == nil {
                HStack(spacing: 4) {
                    Button("Split") { work.split(task) }
                        .buttonStyle(SmallButtonStyle(primary: true))
                        .accessibilityIdentifier("parts.split")
                    Button("Not now") { work.keepWhole(task) }
                        .buttonStyle(SmallButtonStyle(primary: false))
                        .accessibilityIdentifier("parts.notNow")
                }
                .padding(.leading, card ? 0 : -6)
                .padding(.top, 2)
                .padding(.bottom, 8)
            }
        }
        .padding(.leading, inset)
        .padding(.bottom, card ? 0 : 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Parts of “\(task.title)”")
        // A part's words being written: the bar at the bottom steps aside for the keyboard.
        .onChange(of: field) { _, now in router.typingPart = now != nil }
        .onDisappear { if field != nil { router.typingPart = false } }
    }
}

/// A box drawn dashed: a part that isn't one yet (Claude's offer, or the line a new one is written on).
struct DashedBox: View {
    var size: CGFloat = 16
    var fill = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size <= 14 ? 4 : 5, style: .continuous)
        shape
            .fill(fill ? Color.surface : .clear)
            .overlay { shape.strokeBorder(.checkRing, style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2.5])) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// A part Claude offers: its box dashed (it isn't a part yet), its words and its size.
private struct OfferRow: View {
    let part: SplitPart

    var body: some View {
        HStack(spacing: 6) {
            DashedBox(size: 16, fill: true)
            Text(part.title)
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(.ink2)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            SizeTag(size: part.size)
                .frame(width: 44)
        }
        .frame(minHeight: 36)
        .padding(.trailing, PartRow.trailing)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(part.title), \(SizeTag.spoken(part.size))")
    }
}

/// One of a task's parts: its box, its words and its size. On a picked task a tap on the words edits them (cleared, the
/// part goes) and × takes the part out; a part nobody sized shows its tag once the task is picked.
private struct PartRow: View {
    let task: TaskItem
    let part: TaskPart
    let selected: Bool
    let card: Bool
    var field: FocusState<PartsList.Field?>.Binding
    let work: PartsWork

    /// Room kept at the row's end, under the task's own end (iPhone: none; the × stands there).
    static let trailing: CGFloat = 0

    @State private var words = ""
    /// The words are a field (the keyboard comes to it once it is there).
    @State private var editing = false

    var body: some View {
        HStack(alignment: card ? .top : .center, spacing: card ? 8 : 6) {
            Button { work.toggle(task, part) } label: {
                CheckCircle(checked: part.done, size: card ? 14 : 16)
                    .frame(width: 44, height: card ? 32 : 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, card ? -15 : -14)
            .padding(.vertical, card ? -9 : 0)
            .padding(.top, card ? 2 : 0)
            .sensoryFeedback(trigger: part.done) { _, done in done ? .impact(flexibility: .soft, intensity: 0.6) : .selection }
            .accessibilityLabel(part.done ? "Mark “\(part.title)” as open" : "Mark “\(part.title)” as done")
            .accessibilityValue(part.done ? "Done" : "Open")
            .accessibilityIdentifier("part.checkbox")
            if editing {
                TextField("Part", text: $words)
                    .font(.token(card ? Tokens.Typography.footnote : Tokens.Typography.body))
                    .foregroundStyle(.ink)
                    .focused(field, equals: .part(part.id))
                    .submitLabel(.done)
                    .onSubmit { field.wrappedValue = nil }
                    .onKeyPress(.escape) {
                        words = part.title
                        field.wrappedValue = nil
                        return .handled
                    }
                    .onAppear {
                        Task {
                            try? await Task.sleep(for: .milliseconds(50))
                            field.wrappedValue = .part(part.id)
                        }
                    }
                    .onChange(of: words) { _, w in if w.count > Parts.titleMax { words = String(w.prefix(Parts.titleMax)) } }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Part")
                    .accessibilityIdentifier("part.field")
            } else {
                Text(part.title)
                    .font(.token(card ? Tokens.Typography.footnote : Tokens.Typography.body))
                    .foregroundStyle(part.done ? .ink3 : .ink)
                    .lineLimit(card ? 2 : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // The first tap picks the task, as on its words.
                        guard selected else { return select() }
                        words = part.title
                        editing = true
                    }
                    .accessibilityAddTraits(selected ? .isButton : [])
                    .accessibilityHint(selected ? "Edits the part" : "")
                    .accessibilityIdentifier("part.\(part.title)")
            }
            if !card {
                if part.size != nil || selected {
                    PartSizeButton(part: part) { work.size(task, part, $0) }
                }
                if selected {
                    Button { work.remove(task, part) } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.ink3)
                            .frame(width: 36, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove “\(part.title)”")
                    .accessibilityIdentifier("part.remove")
                }
            }
        }
        .frame(minHeight: card ? 26 : 44)
        .padding(.trailing, Self.trailing)
        .accessibilityElement(children: .contain)
        .onChange(of: field.wrappedValue) { was, now in
            // Leaving the field keeps the words, as Return does (Esc has put them back first).
            guard editing, was == .part(part.id), now != was else { return }
            editing = false
            work.rename(task, part, to: words)
        }
    }

    @Environment(Router.self) private var router
    private func select() { router.selectedTask = task.id }
}

/// The tag at a part's end: a tap opens the six sizes, as on its task.
private struct PartSizeButton: View {
    let part: TaskPart
    let pick: (TaskSize) -> Void

    var body: some View {
        Menu {
            SizeOptions(current: part.size, pick: pick)
        } label: {
            SizeTag(size: part.size, done: part.done)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .menuOrder(.fixed)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(SizeTag.spoken(part.size))
        .accessibilityHint(part.size == nil ? "Set it" : "Change")
        .accessibilityIdentifier("part.size")
    }
}

/// The line a new part is written on: Return adds it and starts the next; Return on an empty line, Esc or leaving the
/// field closes it (words left in it are kept). The last part a task can have closes it too.
private struct NewPartRow: View {
    let task: TaskItem
    let card: Bool
    var field: FocusState<PartsList.Field?>.Binding
    let work: PartsWork

    @Environment(Router.self) private var router
    @State private var words = ""

    var body: some View {
        let last = (task.parts?.count ?? 0) >= Parts.most - 1
        HStack(alignment: card ? .top : .center, spacing: card ? 8 : 6) {
            DashedBox(size: card ? 14 : 16)
                .padding(.top, card ? 3 : 0)
            TextField(task.parts == nil ? "First part" : "Next part", text: $words,
                      prompt: Text(task.parts == nil ? "First part" : "Next part").foregroundStyle(.ink3))
                .font(.token(card ? Tokens.Typography.footnote : Tokens.Typography.body))
                .foregroundStyle(.ink)
                .focused(field, equals: .new)
                .submitLabel(last ? .done : .next)
                .onSubmit {
                    let title = Parts.clean(words)
                    words = ""
                    if !title.isEmpty { work.add(task, words: title) }
                    if title.isEmpty || last { close() } else { field.wrappedValue = .new }
                }
                .onKeyPress(.escape) {
                    words = ""
                    close()
                    return .handled
                }
                .onChange(of: words) { _, w in if w.count > Parts.titleMax { words = String(w.prefix(Parts.titleMax)) } }
                .accessibilityLabel("New part of “\(task.title)”")
                .accessibilityIdentifier("part.new")
        }
        .frame(minHeight: card ? 26 : 44)
        .onAppear {
            Task {
                try? await Task.sleep(for: .milliseconds(80))
                field.wrappedValue = .new
            }
        }
        .onChange(of: field.wrappedValue) { was, now in
            // The keyboard went elsewhere: what was written is kept, and the line closes. Return can let go of the
            // keyboard for a moment before the line takes it back for the next part: only a lasting leave counts.
            guard was == .new, now != .new else { return }
            Task {
                if now == nil { try? await Task.sleep(for: .milliseconds(250)) }
                guard field.wrappedValue != .new else { return }
                let title = Parts.clean(words)
                words = ""
                if !title.isEmpty { work.add(task, words: title) }
                if router.writingPart == task.id { router.writingPart = nil }
            }
        }
    }

    private func close() {
        field.wrappedValue = nil
        router.writingPart = nil
    }
}

/// The web's small buttons under an offer: Split in black (white in dark mode), Not now plain.
private struct SmallButtonStyle: ButtonStyle {
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
        configuration.label
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(primary ? Color.onPrimary : .ink2)
            .padding(.horizontal, primary ? 13 : 10)
            .frame(minHeight: 30)
            .background { if primary { shape.fill(.primaryFill) } else if configuration.isPressed { shape.fill(.surface3) } }
            .opacity(configuration.isPressed && primary ? 0.85 : 1)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }
}
