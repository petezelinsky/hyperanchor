import SwiftUI
import UIKit

// A big task's parts, inside its card (the web's TaskParts.tsx). Claude's offer first: "Split into 4" beside the task's
// words, dashed like every suggestion, with the spark that marks what Claude did. A tap shows the parts inside the task,
// each with its size; Split makes them the task's parts, Keep as one takes the offer away for good. Once split, each part
// has its own box and size, the task's box is drawn round as they get done, and the count beside the words folds them
// away and back. In the week they wait to be unfolded, and the offer waits for the day: the week's list then shows them
// as Day does, the board's narrow cards as one short line each, without sizes.

/// What a task's parts can do, wherever it is listed: the store's changes, with the web's toasts and Undo, and the way
/// the list lets a task that ticks itself (its last part done) stay a moment before it goes down to what's done.
@MainActor
struct PartsWork {
    let store: TaskStore
    let toaster: Toaster
    /// The task is about to tick itself: it stays where it is a moment, as a ticked task does, then travels.
    var hold: (String) -> Void = { _ in }

    func toggle(_ task: TaskItem, _ part: TaskPart) {
        let finished = run(task, next: task.parts?.map { $0.id == part.id ? TaskPart(id: $0.id, title: $0.title, size: $0.size, done: !$0.done) : $0 }) {
            store.togglePart(task.id, part: part.id)
        }
        // (The part that finishes the task is felt as the task done.)
        if !finished { Haptics.ticked(!part.done) }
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
        Haptics.select()
    }

    func remove(_ task: TaskItem, _ part: TaskPart) {
        run(task, next: task.parts?.filter { $0.id != part.id }) { store.removePart(task.id, part: part.id) }
    }

    func add(_ task: TaskItem, words: String) {
        run(task, next: nil) { store.addPart(task.id, words: words) }
    }

    func split(_ task: TaskItem) {
        animated(TaskActions.motion(Motion.settle)) { store.split(task.id) }
        Haptics.add()
    }

    func keepWhole(_ task: TaskItem) {
        let notice = animated(TaskActions.motion(Motion.settle)) { store.keepWhole(task.id) }
        show(notice)
    }

    /// A change to the parts. Where it finishes the task (`next` all done) the task stays a moment, then goes down.
    /// Whether it did.
    @discardableResult
    private func run(_ task: TaskItem, next: [TaskPart]?, _ change: () -> TaskStore.PartsOutcome) -> Bool {
        if !task.done, let next, !next.isEmpty, next.allSatisfy(\.done) { hold(task.id) }
        let outcome = animated(TaskActions.motion(Motion.settle)) { change() }
        if outcome.finished { Haptics.done() }
        show(outcome.notice)
        return outcome.finished
    }

    private func show(_ notice: TaskStore.Notice?) {
        guard let notice else { return }
        guard let step = notice.undo else { return toaster.show(notice.message) }
        toaster.show(notice.message, action: "Undo") { [store] in
            animated(TaskActions.motion(Motion.settle)) { _ = store.undo(step) }
        }
    }
}

/// Whether a task's parts start out unfolded: in the day's list a task under way shows them and a finished one folds them
/// away; in the week they wait to be unfolded (`card`).
@MainActor
enum PartsFold {
    /// The tasks whose parts were folded away by hand: they stay folded when the list is drawn anew (another day and back).
    private static var folded: Set<String> = []

    static func starts(_ task: TaskItem, card: Bool) -> Bool {
        !card && task.parts != nil && !task.done && !folded.contains(task.id)
    }

    /// A task's own parts, folded away or out again by hand in the day's list. (Claude's offer waits to be opened each time.)
    static func remember(_ task: TaskItem, open: Bool) {
        guard task.parts != nil else { return }
        if open { folded.remove(task.id) } else { folded.insert(task.id) }
    }

    /// Opened by the person, the card comes wholly into view, unless it is as tall as the page.
    static func opened(_ task: TaskItem, _ router: Router) {
        if (task.parts?.count ?? Parts.offer(task)?.count ?? 0) <= 8 { router.openedCard = task.id }
    }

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

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Grows its frame with the words in it (Dynamic Type).
    @TextScale(relativeTo: .footnote) private var scale: CGFloat

    /// Split, the offer goes before the count comes: they stand in one place.
    private static let swap = AnyTransition.asymmetric(insertion: .opacity.animation(Motion.out(Tokens.Motion.fast).delay(0.1)),
                                                       removal: .opacity.animation(Motion.out(0.1)))

    var body: some View {
        if let parts = task.parts {
            let (got, of) = Parts.tally(parts)
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: "\(got) of \(of)")
                Image(systemName: "chevron.down")
                    .font(.icon((card ? 8 : 10) * scale))
                    .rotationEffect(.degrees(open ? 0 : -90))
            }
            .font(.token(card ? Tokens.Typography.caption : Tokens.Typography.footnote))
            .monospacedDigit()
            .foregroundStyle(DayInk.quiet)
            .padding(.horizontal, card ? 4 : 6)
            // (under the title, with the largest text, its words start where the title's do)
            .padding(.leading, !card && typeSize.isAccessibilitySize ? -6 : 0)
            .frame(height: (card ? 22 : 24) * scale)
            .fixedSize()
            .contentShape(Rectangle().inset(by: -10))
            .onTapGesture(perform: toggle)
            .help(open ? "Hide the parts" : "Show the parts")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(of == 1 ? "\(got) of \(of) part done" : "\(got) of \(of) parts done")
            .accessibilityIdentifier("task.partsCount")
            .transition(Self.swap)
        } else if let offer = Parts.offer(task), !card {
            let shape = Capsule()
            HStack(spacing: 5) {
                Spark(size: 14 * scale)
                    .foregroundStyle(.ink)
                Text("Split into \(offer.count)")
            }
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(open ? .ink : .ink2)
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(height: 24 * scale)
            .background { if open { shape.fill(.surface3) } }
            .overlay { if !open { shape.strokeBorder(.ink4, style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5])) } }
            .fixedSize()
            .contentShape(Rectangle().inset(by: -10))
            .onTapGesture(perform: toggle)
            .accessibilityElement(children: .ignore)
            // (said with the title it stands beside)
            .accessibilityLabel("Split into \(offer.count) \(offer.count == 1 ? "part" : "parts"): Claude’s idea")
            .accessibilityIdentifier("task.splitOffer")
            .transition(Self.swap)
        }
    }

    /// Whether a task shows a chip at all.
    static func shows(_ task: TaskItem, card: Bool) -> Bool { task.parts != nil || (!card && Parts.offer(task) != nil) }
}

// MARK: - The list under the words

/// Under a task's words, inside its card: the parts Claude offers (with Split and Keep as one), or the task's own parts,
/// and the line a new part is written on. `inset` puts the parts' boxes a little in from the task's words.
struct PartsList: View {
    let task: TaskItem
    let selected: Bool
    /// A narrow card of the week's board: small lines, without sizes.
    var card = false
    /// Claude's offer shows here, until the task has parts.
    var offers = true
    /// From the card's leading edge to the parts' boxes.
    var inset: CGFloat = 48
    let work: PartsWork
    /// A tap on a part's words before the task is picked: what a tap on the task's own words does.
    let pick: () -> Void

    @Environment(Router.self) private var router
    @FocusState private var field: Field?

    enum Field: Hashable {
        case part(String)
        case new
    }

    var body: some View {
        let offer = card || !offers ? nil : Parts.offer(task)
        let writing = router.writingPart == task.id
        VStack(alignment: .leading, spacing: 0) {
            if let parts = task.parts {
                ForEach(parts) { part in
                    PartRow(task: task, part: part, selected: selected, card: card, field: $field, work: work, pick: pick)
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
                        .buttonStyle(PrimaryButtonStyle(fill: false, compact: true))
                        .accessibilityIdentifier("parts.split")
                    Button("Keep as one") { work.keepWhole(task) }
                        .buttonStyle(QuietButtonStyle())
                        .accessibilityIdentifier("parts.keepWhole")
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
        .onChange(of: field) { _, now in
            if now != nil { router.typingPart = task.id } else { stopTyping() }
        }
        // The page takes the keyboard back: another task was picked, or this one is done.
        .onChange(of: router.typingPart) { was, now in
            if was == task.id, now != was, field != nil { field = nil }
        }
        // The parts can go with the keyboard still in them (the task moved, or its day): the bar comes back all the same.
        .onDisappear {
            stopTyping()
            if router.writingPart == task.id { router.writingPart = nil }
        }
    }

    private func stopTyping() {
        if router.typingPart == task.id { router.typingPart = nil }
    }
}

/// A box drawn dashed: a part that isn't one yet (Claude's offer, or the line a new one is written on).
struct DashedBox: View {
    var size: CGFloat = 16
    var fill = false

    var body: some View {
        Circle()
            .fill(fill ? Color.surface : .clear)
            .overlay { Circle().strokeBorder(.checkRing, style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2.5])) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

private extension View {
    /// Beside words set on their first line (`.firstTextBaseline`): centred on that line, however many there are.
    func onFirstLine() -> some View { modifier(OnFirstLine()) }

    /// The room around a part's words in a list: 44 points with one line, and as much under the last of several. (The
    /// largest text has less of it, a narrow card none.)
    func partWords(_ typeSize: DynamicTypeSize, in card: Bool = false) -> some View {
        padding(.vertical, card ? 0 : typeSize.isAccessibilitySize ? 6 : 12)
    }
}

private struct OnFirstLine: ViewModifier {
    /// From the line's foot to the middle of its letters.
    @ScaledMetric(relativeTo: .body) private var middle: CGFloat = 5.5

    func body(content: Content) -> some View {
        content.alignmentGuide(.firstTextBaseline) { [middle] in $0[VerticalAlignment.center] + middle }
    }
}

/// A part Claude offers: its box dashed (it isn't a part yet), its words, whole, and its size, each where the part's own
/// will be, so Split turns the offer into parts in place.
private struct OfferRow: View {
    let part: SplitPart

    @Environment(\.narrowWindow) private var narrow
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            DashedBox(size: 16, fill: true)
                .onFirstLine()
            Text(part.title)
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .partWords(typeSize)
                .frame(maxWidth: .infinity, alignment: .leading)
            SizeTag(size: part.size)
                .frame(width: 44)
                .onFirstLine()
        }
        .frame(minHeight: 44)
        .padding(.trailing, narrow ? 0 : PartRow.end)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(part.title), \(SizeTag.spoken(part.size))")
    }
}

/// One of a task's parts: its box, its words and its size. On a picked task the words stand whole, a tap on them edits
/// them (cleared, the part goes) and × takes the part out; a part nobody sized shows its tag once the task is picked.
private struct PartRow: View {
    let task: TaskItem
    let part: TaskPart
    let selected: Bool
    let card: Bool
    var field: FocusState<PartsList.Field?>.Binding
    let work: PartsWork
    let pick: () -> Void

    /// iPad: the row's last column, where the task itself has its "…". The × stands there, and the sizes keep to one
    /// column with the task's own. (On iPhone the tag ends the row, and the × comes in after it.)
    static let end: CGFloat = 40

    @Environment(\.narrowWindow) private var narrow

    @State private var words = ""
    /// The words are a field (the keyboard comes to it once it is there).
    @State private var editing = false
    /// On a card a part's words may take two lines: its box is centred on the first.
    @ScaledMetric(relativeTo: .footnote) private var line: CGFloat = 18
    /// The largest text wraps them in a list, too.
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: card ? .top : .firstTextBaseline, spacing: card ? 8 : 6) {
            Button { work.toggle(task, part) } label: {
                CheckCircle(checked: part.done, size: card ? 14 : 16)
                    .frame(width: 44, height: card ? 32 : 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, card ? -15 : -14)
            .frame(height: card ? line : nil)
            .onFirstLine()
            .accessibilityLabel(part.done ? "Mark “\(part.title)” as open" : "Mark “\(part.title)” as done")
            .accessibilityValue(part.done ? "Done" : "Open")
            .accessibilityIdentifier("part.checkbox")
            if editing {
                TitleField("Part", text: $words) { field.wrappedValue = nil }
                    .font(.token(card ? Tokens.Typography.footnote : Tokens.Typography.body))
                    .foregroundStyle(.ink)
                    .lineLimit(1...8)
                    .focused(field, equals: .part(part.id))
                    .submitLabel(.return)
                    .onKeyPress(.escape) {
                        words = part.title
                        field.wrappedValue = nil
                        return .handled
                    }
                    .onAppear {
                        Task {
                            await NextFrame.drawn()
                            field.wrappedValue = .part(part.id)
                        }
                    }
                    .onChange(of: words) { _, w in if w.isLonger(than: Parts.titleMax) { words = w.cut(to: Parts.titleMax) } }
                    .partWords(typeSize, in: card)
                    // (a field has 2 points more under its words than they have by themselves: the row stays as tall)
                    .padding(.bottom, card ? 0 : -2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Part")
                    .accessibilityIdentifier("part.field")
            } else {
                Text(part.title)
                    .font(.token(card ? Tokens.Typography.footnote : Tokens.Typography.body))
                    .foregroundStyle(part.done ? .ink3 : .ink)
                    .lineLimit(card ? 2 : selected ? nil : typeSize.isAccessibilitySize ? 3 : 1)
                    .partWords(typeSize, in: card)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        // The first tap picks the task, as on its words.
                        guard selected else { return pick() }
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
                        .onFirstLine()
                }
                if selected {
                    Button { work.remove(task, part) } label: {
                        Image(systemName: Icon.close)
                            .font(.icon(12))
                            .foregroundStyle(.ink3)
                            .frame(width: narrow ? 36 : 28, height: 44)
                            .padding(.trailing, narrow ? 0 : Self.end - 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.leading, narrow ? 0 : -6)
                    .onFirstLine()
                    .accessibilityLabel("Remove “\(part.title)”")
                    .accessibilityIdentifier("part.remove")
                } else if !narrow {
                    Color.clear.frame(width: Self.end - 6, height: 0)
                }
            }
        }
        .frame(minHeight: card ? 26 : 44)
        .accessibilityElement(children: .contain)
        // Leaving the field keeps the words, as Return does (Esc has put them back first); so does leaving the page.
        .onChange(of: field.wrappedValue) { was, now in
            if was == .part(part.id), now != was { keep() }
        }
        .onDisappear(perform: keep)
    }

    private func keep() {
        guard editing else { return }
        editing = false
        work.rename(task, part, to: words)
    }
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
                .transaction { $0.animation = nil }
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
    @State private var line = NewPartWords()
    @State private var shown = 1.0

    var body: some View {
        @Bindable var line = line
        let last = (task.parts?.count ?? 0) >= Parts.most - 1
        HStack(alignment: card ? .top : .center, spacing: card ? 8 : 6) {
            DashedBox(size: card ? 14 : 16)
                .padding(.top, card ? 3 : 0)
            LineField(text: $line.words, prompt: task.parts == nil ? "First part" : "Next part", style: card ? .footnote : .subheadline,
                      most: Parts.titleMax, returnKey: last ? .default : .next,
                      spoken: "New part of “\(task.title)”", identifier: "part.new") {
                let added = add()
                if added { comeIn() }
                if !added || last { close() }
            } onEscape: {
                line.words = ""
                close()
            }
            .focused(field, equals: .new)
        }
        .frame(minHeight: card ? 26 : 44)
        .opacity(shown)
        .onAppear {
            Task {
                await NextFrame.drawn()
                field.wrappedValue = .new
            }
        }
        .onChange(of: field.wrappedValue) { was, now in
            // The keyboard went elsewhere: what was written is kept, and the line closes.
            guard was == .new, now != .new else { return }
            Task {
                guard field.wrappedValue != .new else { return }
                add()
                if router.writingPart == task.id { router.writingPart = nil }
            }
        }
        // The line left the page with the keyboard still in it (another day, another page).
        .onDisappear { add() }
    }

    /// What is written becomes a part; false: nothing was.
    @discardableResult
    private func add() -> Bool {
        let title = line.take()
        if !title.isEmpty { work.add(task, words: title) }
        return !title.isEmpty
    }

    private func close() {
        field.wrappedValue = nil
        router.writingPart = nil
    }

    /// What was written here has just become a part in this very place: the empty line sets off from under its words, and
    /// comes in once it is clear of them.
    private func comeIn() {
        shown = 0
        Task {
            await NextFrame.drawn()
            withAnimation(Motion.out(Tokens.Motion.fast).delay(0.06)) { shown = 1 }
        }
    }
}

/// The words on the line for a new part, kept by reference: they become a part once, whether the keyboard leaves the line
/// first or the line the page.
@MainActor
@Observable
private final class NewPartWords {
    var words = ""

    func take() -> String {
        defer { words = "" }
        return Parts.clean(words)
    }
}
