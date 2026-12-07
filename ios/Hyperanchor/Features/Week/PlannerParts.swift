import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Pieces Week and Month share: the store's undoable actions with the web's messages, a task's menu, long words broken
// calmly, the card a dragged task becomes, the small square controls of the web's rows and headers, and — on iPhone,
// where new tasks are written in the bar at the bottom — the words that say which day they go to.

/// What Week and Month do with a task: the store's actions, each one undoable, with the web's message and Undo.
@MainActor
struct PlannerActions {
    let store: TaskStore
    let toaster: Toaster
    let today: DayKey

    var tomorrow: DayKey { today.adding(days: 1) }
    /// The first day of next week (`startOfWeek(today) + 7` on the web).
    var nextWeek: DayKey { today.startOfWeek.adding(days: 7) }

    /// Ticks a task or opens it again. As on the web there's no toast: ⌘Z takes it back.
    func toggle(_ task: TaskItem) {
        store.toggle(task.id)
    }

    func move(_ task: TaskItem, to day: DayKey) {
        guard let notice = store.moveTo(task.id, day, today: today) else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        announce(notice)
    }

    func delete(_ task: TaskItem) {
        guard let notice = store.delete(task.id) else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        announce(notice)
    }

    /// A dropped task takes its place: `index` among the day's open tasks (nil: the end of another day).
    func place(_ id: String, on day: DayKey, at index: Int?) {
        let notice = store.place(id, on: day, at: index, today: today)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        announce(notice)
    }

    /// A task dropped into a day sorted for show: what's on screen becomes that day's own order, with the task where it
    /// was dropped, and the order is the person's again (`mine`). Within its own day that's what the toast says ("Switched
    /// to My order"); from another day, "Moved to …" with Undo, as any move.
    func dropIntoSorted(_ id: String, on day: DayKey, by sort: TaskSort, at index: Int, mine: () -> Void) {
        let from = store.task(id)?.date
        let notice = store.dropIntoSorted(id, on: day, by: sort, at: index, today: today)
        mine()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if from == day { toaster.show("Switched to My order") } else { announce(notice) }
    }

    /// A new task at the top of its day, after the one written just before it (so a run lands in the order written),
    /// with the size it takes from the composer (the person's pick or Claude's guess).
    @discardableResult
    func create(_ title: String, on day: DayKey, after: String?, size: SizeChange? = nil) -> TaskItem? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        return store.createAtTop(title: String(t.prefix(TaskItem.titleMax)), date: day, after: after, size: size?.size, sizeBy: size?.by ?? .me)
    }

    /// iPhone, from the bar at the bottom: a new task after the last of its day's open tasks, so a run of them lands
    /// in the order written (as in Day).
    @discardableResult
    func createAtEnd(_ title: String, on day: DayKey, size: SizeChange? = nil) -> TaskItem? {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        let last = store.openInOrder(on: day).last
        return store.create(title: String(t.prefix(TaskItem.titleMax)), date: day, position: TaskSorting.placeBetween(last, nil),
                            size: size?.size, sizeBy: size?.by ?? .me)
    }

    /// A size picked from the tag or the menu, felt lightly. As on the web there's no toast: ⌘Z (or a shake) takes it
    /// back.
    func setSize(_ task: TaskItem, _ size: TaskSize) {
        guard task.size != size else { return }
        store.setSize(task.id, size)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Ties a task to a goal, or lets it go (nil). As on the web there's no toast: ⌘Z takes it back.
    func link(_ task: TaskItem, to goalId: String?) {
        store.link(task.id, to: goalId)
    }

    private func announce(_ notice: TaskStore.Notice?) {
        guard let notice else { return }
        if let step = notice.undo {
            toaster.show(notice.message, action: "Undo") { [store] in store.undo(step) }
        } else {
            toaster.show(notice.message)
        }
    }
}

/// A task's actions, as the web's menu (⋯ and the long press): done or open, edit, its size, three moves, the goal it is
/// a step towards, delete.
struct PlannerTaskMenu: View {
    let task: TaskItem
    let today: DayKey
    let toggle: () -> Void
    var edit: (() -> Void)?
    let setSize: (TaskSize) -> Void
    let move: (DayKey) -> Void
    /// The goals it can be a step towards, tying it to one (nil lets it go), and the way to one.
    var goals: [Goal] = []
    var link: (String?) -> Void = { _ in }
    var openGoal: (String) -> Void = { _ in }
    let delete: () -> Void

    var body: some View {
        let tomorrow = today.adding(days: 1)
        let nextWeek = today.startOfWeek.adding(days: 7)
        Button(task.done ? "Mark as open" : "Mark as done", systemImage: task.done ? "square" : "checkmark.square", action: toggle)
        if let edit {
            Button("Edit", systemImage: "pencil", action: edit)
        }
        SizeMenu(task: task, pick: setSize)
        Divider()
        Button("Move to today", systemImage: "arrow.down.to.line") { move(today) }
            .disabled(task.date == today)
        Button("Move to tomorrow", systemImage: "arrow.right") { move(tomorrow) }
            .disabled(task.date == tomorrow)
        Button("Move to next week", systemImage: "arrow.right.to.line") { move(nextWeek) }
            .disabled(task.date == nextWeek)
        GoalChoices(task: task, goals: goals, link: link, open: openGoal)
        Divider()
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
}

/// Long words in narrow columns break with a hyphen, but only words of ten letters or more, and never closer than four
/// letters to either end: never "li-brary" or "den-tist" (`hyphens-calm` on the web). The breaks are soft hyphens where
/// the word's language allows one; they show only when a line actually breaks there.
@MainActor
enum CalmHyphens {
    private static var cache: [String: String] = [:]
    private static var locales: [String: CFLocale] = [:]

    static func apply(_ text: String) -> String {
        if let known = cache[text] { return known }
        var out = ""
        var word = ""
        for ch in text {
            if ch.isLetter {
                word.append(ch)
            } else {
                out += hyphenated(word)
                word = ""
                out.append(ch)
            }
        }
        out += hyphenated(word)
        if cache.count > 400 { cache.removeAll() }
        cache[text] = out
        return out
    }

    private static func hyphenated(_ word: String) -> String {
        guard word.count >= 10, let locale = locale(for: word) else { return word }
        let cf = word as CFString
        let length = CFStringGetLength(cf)
        var breaks: Set<Int> = []
        var before = length
        while before > 0 {
            let at = CFStringGetHyphenationLocationBeforeIndex(cf, before, CFRange(location: 0, length: length), 0, locale, nil)
            if at == kCFNotFound || at <= 0 { break }
            if at >= 4, length - at >= 4 { breaks.insert(at) }
            before = at
        }
        guard !breaks.isEmpty else { return word }
        var out: [UInt16] = []
        for (i, unit) in word.utf16.enumerated() {
            if breaks.contains(i) { out.append(0x00AD) }
            out.append(unit)
        }
        return String(decoding: out, as: UTF16.self)
    }

    /// Cyrillic words by Russian rules, the rest by the device's language (or English where it has none).
    private static func locale(for word: String) -> CFLocale? {
        let cyrillic = word.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
        let preferred = cyrillic ? "ru" : (Locale.current.language.languageCode?.identifier ?? "en")
        for id in [preferred, "en"] {
            if let known = locales[id] { return known }
            if let made = CFLocaleCreate(nil, CFLocaleIdentifier(rawValue: id as CFString)), CFStringIsHyphenationAvailableForLocale(made) {
                locales[id] = made
                return made
            }
        }
        return nil
    }
}

/// Dragging tasks between days. The drag carries the task's title as text (so it reads well dropped into another app);
/// the screen remembers which task it started from.
@MainActor
enum TaskDrop {
    /// The drop goes ahead only if what arrives is that task's title: a drag that ended elsewhere leaves its task
    /// remembered, and text dragged in from another app must not move it.
    static func confirm(_ info: DropInfo, title: String, then commit: @escaping @MainActor () -> Void) {
        guard let provider = info.itemProviders(for: [.plainText]).first else { return }
        _ = provider.loadObject(ofClass: String.self) { text, _ in
            Task { @MainActor in
                if text == title { commit() }
            }
        }
    }

    /// What a drag of `task` carries.
    static func provider(for task: TaskItem) -> NSItemProvider {
        NSItemProvider(object: task.title as NSString)
    }
}

/// What a dragged task looks like under the finger: its card, lifted, with its box, its title and its size tag (the
/// web's drag ghost).
struct TaskDragPreview: View {
    let task: TaskItem
    var width: CGFloat = 260

    var body: some View {
        let card = RoundedRectangle(cornerRadius: TaskCard.radius, style: .continuous)
        HStack(spacing: 12) {
            CheckCircle(checked: task.done, size: 18)
            Text(task.title)
                .font(.token(Tokens.Typography.body))
                .foregroundStyle(task.done ? .ink3 : .ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            SizeTag(size: task.size, done: task.done)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: width, alignment: .leading)
        .background(.surface, in: card)
        .overlay(card.strokeBorder(.line2, lineWidth: 1))
    }
}

/// The small square with + that starts a new task (the mark of the web's "New task" lines).
struct PlusTile: View {
    var body: some View {
        Image(systemName: Icon.plus)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.ink2)
            .frame(width: 18, height: 18)
            .background(.surface2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.line, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// "+" in a day's head: a quiet plus in a 24-point square (the web's), answering in a 44-point one. On iPhone, where it
/// picks the day the bar at the bottom writes to, the picked day's is a filled tile.
struct DayPlusButton: View {
    let label: String
    /// The day new tasks go to (iPhone's Week).
    var chosen = false
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 7, style: .continuous)
        Button(action: action) {
            Image(systemName: Icon.plus)
                .font(.system(size: 12, weight: chosen ? .semibold : .regular))
                .foregroundStyle(chosen ? Color.onPrimary : .ink3)
                .frame(width: 24, height: 24)
                .background { if chosen { tile.fill(.primaryFill) } }
                .contentShape(.hoverEffect, tile)
                .hoverEffect(.highlight)
                .padding(10)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .padding(-10)
        .animation(Motion.choose(Motion.out(Tokens.Motion.fast), reduceMotion: reduceMotion), value: chosen)
        .accessibilityLabel(label)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// While a task's title is edited in place, this takes the place of "…": a check that finishes the edit (Return, a
/// tap on another task and dragging the list do too). The same mark as in Day's rows.
struct EditDoneButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "checkmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.onPrimary)
                .frame(width: 28, height: 28)
                .background(.primaryFill, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("Done editing")
        .accessibilityIdentifier("task.editDone")
    }
}

/// iPhone: the task just written in the bar at the bottom, to bring into view above the keyboard. Return takes the
/// on-screen keyboard away for a moment and brings it back; a list asked to show a row in between lines it up with the
/// room it has just then — where the keyboard is about to be. So the task is shown at once and, when the keyboard comes
/// back within a moment, again.
@MainActor
final class JustWritten {
    private var id: String?
    private var at = Date.distantPast

    func note(_ id: String) {
        self.id = id
        at = .now
    }

    /// The task written within the last second, if there is one.
    var task: String? { Date.now.timeIntervalSince(at) < 1 ? id : nil }
}

/// iPhone: which day the bar at the bottom writes to, said in its empty field where the page shows more than one day
/// (Week, Month): "New task · Today", "· Tomorrow", "· Tuesday" for a day of the week on screen, "· Nov 20" otherwise.
/// The day is the word that matters, so it is never the one cut off: on a narrow phone the weekday is short ("· Tue"),
/// and at larger text sizes the field says the day alone ("Tuesday").
enum ComposerPlace {
    /// How much the field has room for.
    enum Room {
        /// "New task · Tuesday"
        case full
        /// "New task · Tue"
        case tight
        /// "Tuesday"
        case least

        /// `width`: the page's; `typeSize`: the text size in use.
        init(width: CGFloat, typeSize: DynamicTypeSize) {
            self = typeSize > .large ? .least : width < 390 ? .tight : .full
        }
    }

    /// `week`: the days on screen, where a weekday's name is enough to tell which day is meant.
    static func placeholder(for day: DayKey, today: DayKey, week: ClosedRange<DayKey>? = nil, room: Room = .full) -> String {
        let name = name(day, today: today, week: week, short: room == .tight)
        return room == .least ? name : "New task · " + name
    }

    /// The field's name for VoiceOver, which always has room for the day: "New task, Tuesday".
    static func spoken(for day: DayKey, today: DayKey, week: ClosedRange<DayKey>? = nil) -> String {
        "New task, " + name(day, today: today, week: week)
    }

    static func name(_ day: DayKey, today: DayKey, week: ClosedRange<DayKey>? = nil, short: Bool = false) -> String {
        if let relative = Dates.relative(day, today: today) { return relative }
        if let week, week.contains(day) { return short ? Dates.dayShort(day) : Dates.dayName(day) }
        return Dates.short(day) + (day.year != today.year ? ", \(day.year)" : "")
    }
}
