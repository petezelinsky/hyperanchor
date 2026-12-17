import SwiftUI

/// The sheet with the tasks (VoiceScreen.tsx, on a phone): it comes up from under the screen and lifts the stage with it,
/// the sphere staying in sight above, smaller; it never takes more than half the screen (a long list scrolls inside),
/// unless half is too little for two tasks (an iPhone on its side): then up to 280 points. Lines fill in
/// while it sorts, then the tasks come in one by one, each editable in place (its title, and its note when it has one),
/// movable to another day (any day) or left out; no checkboxes. Its handle and its header pull it back down, and the
/// tasks stay ("Review N tasks" on the stage brings them back). Add them, speak (or type) more, or leave, which asks
/// first while tasks are in hand. No scrim: Cancel and "Type instead" stay in reach. While a task is being reworded,
/// Return ends the edit, and so does a tap on the sheet beside the field.
struct ReviewSheet: View {
    @Bindable var model: SpeakModel
    let wide: Bool
    let today: DayKey
    /// The most the sheet takes: half the screen (above the home bar), or all the room under the header when the
    /// keyboard leaves less.
    let maxHeight: CGFloat
    let add: () -> Void

    @Environment(\.showsKeyHints) private var keyHints
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var listHeight: CGFloat = 0
    /// The handle's and header's height, and the footer's: the list gets the rest, up to half the screen.
    @State private var top: CGFloat = 80
    @State private var bottom: CGFloat = 64
    /// How far the sheet is being pulled down (points), while it's held.
    @State private var pull: CGFloat = 0
    /// The task being reworded: its title or its note has the keyboard.
    @FocusState private var field: DraftField?

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                handle
                header
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { top = $0 }
            ScrollView {
                list.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    withAnimation(reduceMotion ? nil : Motion.out()) { listHeight = height }
                }
            }
            // As tall as its tasks, until the sheet would pass its limit; then it scrolls. A set height: the stage
            // takes whatever is left.
            .frame(height: max(0, min(listHeight, maxHeight - top - bottom)))
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .hairline(.top)
            footer
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottom = $0 }
        }
        .background {
            // Down to the screen's edge, under the home bar. A tap on the sheet beside the fields ends an edit.
            shape.fill(Color.elevated)
                .onTapGesture { if field != nil { field = nil } }
                .ignoresSafeArea(.container, edges: .bottom)
        }
        .overlay {
            shape.strokeBorder(Color.line, lineWidth: 1)
                .padding(.bottom, -1)
                .ignoresSafeArea(.container, edges: .bottom)
                .allowsHitTesting(false)
        }
        // (the design's "rise": as before in light, deeper in dark)
        .elevation(Tokens.Shadow.rise, in: shape)
        .frame(maxWidth: wide ? 720 : .infinity)
        .padding(.horizontal, wide ? 16 : 0)
        .offset(y: pull)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tasks to add")
        .accessibilityAction(.escape) { model.discard() }
        .accessibilityIdentifier("speak.window")
    }

    // MARK: Pulling it down

    /// The handle: a short bar in a strip at the top that takes the finger.
    private var handle: some View {
        Capsule()
            .fill(Color.line2)
            .frame(width: 40, height: 5)
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .bottom)
            .contentShape(Rectangle())
            .gesture(pulling)
            .accessibilityHidden(true)
    }

    /// Held by its handle or its header, the sheet follows the finger down (and only a little up); let go far enough,
    /// or quickly, it goes down for good, else it springs back.
    private var pulling: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { value in
                let raw = value.translation.height
                pull = raw > 0 ? raw : raw / 4
            }
            .onEnded { value in
                if pull > 120 || (value.velocity.height > 600 && pull > 30) {
                    field = nil
                    model.lower()
                } else {
                    withAnimation(Motion.choose(.easeOut(duration: Tokens.Motion.base), reduceMotion: reduceMotion)) { pull = 0 }
                }
            }
    }

    // MARK: Header

    private var header: some View {
        let n = model.count
        return HStack(spacing: 12) {
            if model.busy { RingSpinner() }
            VStack(alignment: .leading, spacing: 0) {
                Text(model.busy ? model.doing : n > 0 ? "\(VoiceCopy.tasks(n)) to add" : "Nothing to add yet")
                    .font(.token(Tokens.Typography.headline, weight: .semibold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .accessibilityAddTraits(.isHeader)
                if !model.busy, n > 0 {
                    Text("Edit a task, change its day, or leave it out.")
                        .font(.token(Tokens.Typography.caption))
                        .foregroundStyle(Color.ink3)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // The same round glass cross as every other sheet's.
            SheetCloseButton { model.discard() }
                .keyboardShortcut(model.confirming ? nil : .cancelAction)
                .accessibilityIdentifier("speak.close")
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
        .gesture(pulling)
    }

    // MARK: The tasks

    private var list: some View {
        let items = model.drafts.items
        return VStack(spacing: 0) {
            ForEach(items) { draft in
                DraftRow(model: model, draft: draft, today: today, last: draft.id == items.last?.id && !model.busy && model.problem == nil,
                         field: $field, editing: field?.draft == draft.id, noting: field == .note(draft.id))
                    .modifier(ComingIn(order: model.fresh[draft.id]) { model.fresh[draft.id] = nil })
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
            // While it sorts: lines where the tasks will be.
            if model.busy { SkeletonRows() }
            if let problem = model.problem, !model.busy {
                Text(problem.message)
                    .font(.token(Tokens.Typography.body))
                    .foregroundStyle(Color.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 16)
            } else if model.out, !model.busy, !items.isEmpty {
                // Why there's no speaking more: said once, quietly, under the tasks.
                Text(VoiceCopy.limit)
                    .font(.token(Tokens.Typography.footnote))
                    .foregroundStyle(Color.ink3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
            }
        }
        .animation(reduceMotion ? Motion.reduced : Motion.out(), value: items.map(\.id))
    }

    // MARK: Footer

    private var footer: some View {
        let n = model.count
        // Side by side, as on the web; one above the other at the largest text sizes.
        let stacked = typeSize.isAccessibilitySize
        return Group {
            if model.confirming {
                if stacked {
                    VStack(alignment: .leading, spacing: 10) { confirmation(n) }
                } else {
                    HStack(spacing: 8) { confirmation(n) }
                }
            } else if stacked {
                VStack(spacing: 8) { actions(n) }
            } else {
                HStack(spacing: 8) { actions(n) }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(minHeight: 64)
        .hairline(.top)
    }
    @ViewBuilder
    private func confirmation(_ n: Int) -> some View {
        Text(n == 1 ? "Leave without adding this task?" : "Leave without adding these \(n) tasks?")
            .font(.token(Tokens.Typography.body))
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        let stacked = typeSize.isAccessibilitySize
        HStack(spacing: 8) {
            VoiceButton("Keep", variant: .secondary, fill: stacked, wide: wide) { model.confirming = false }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("speak.keep")
            VoiceButton("Leave", variant: .dangerQuiet, fill: stacked, wide: wide, action: model.close)
                .accessibilityIdentifier("speak.leave")
        }
        .fixedSize(horizontal: !stacked, vertical: false)
    }

    @ViewBuilder
    private func actions(_ n: Int) -> some View {
        if model.problem?.again != nil, !model.busy {
            VoiceButton("Try again", variant: .secondary, fill: !wide, wide: wide, action: model.retry)
                .accessibilityIdentifier("speak.retry")
        } else {
            VoiceButton(variant: .secondary, fill: !wide, wide: wide, action: model.more) {
                if model.typing {
                    Text("Type more")
                } else {
                    SkyLabel(text: n > 0 ? "Speak more" : "Speak again")
                }
            }
            .wakesSkyMark()
            .disabled(model.busy || model.out)
            .accessibilityIdentifier("speak.more")
        }
        if wide { Spacer(minLength: 0) }
        VoiceButton(variant: .primary, fill: !wide, wide: wide, action: add) {
            HStack(spacing: 8) {
                Text(n > 0 ? "Add \(VoiceCopy.tasks(n))" : "Add tasks")
                if n > 0, !model.busy, keyHints { KeyHint(key: "↵", tone: .onPrimary) }
            }
        }
        .disabled(n == 0 || model.busy)
        .keyboardShortcut(.return, modifiers: [])
        .accessibilityIdentifier("speak.add")
    }
}

/// Which of the sheet's fields has the keyboard: a task's title or its note.
enum DraftField: Hashable {
    case title(UUID)
    case note(UUID)

    var draft: UUID {
        switch self {
        case .title(let id), .note(let id): id
        }
    }
}

/// One task to add: its title (and note) to reword in place, its day, and a way to leave it out (a line of the sheet on
/// an iPhone, a card under the sky on an iPad).
struct DraftRow: View {
    let model: SpeakModel
    let draft: TaskDraft
    let today: DayKey
    /// The last line of the list: the footer's own line is under it.
    let last: Bool
    var field: FocusState<DraftField?>.Binding
    /// Its title or its note is being reworded; its note is.
    let editing: Bool
    let noting: Bool

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picking = false

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    words
                    HStack(spacing: 4) {
                        day
                        Spacer(minLength: 0)
                        leaveOut
                    }
                }
                .padding(.vertical, 8)
            } else {
                HStack(spacing: 8) {
                    words
                    day
                    leaveOut
                }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 6)
        .frame(minHeight: 52)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(Color.line).frame(height: 1) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Leave out") { model.drafts.leaveOut(draft.id) }
    }

    /// The title, and the note under it when there is one (or while it's being written).
    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            TextField("Task", text: titleBinding, axis: .vertical)
                .font(.callout)
                .foregroundStyle(Color.ink)
                // A plain Return (the "done" key is bright blue from iOS 26 on); it ends the edit.
                .submitLabel(.return)
                .focused(field, equals: .title(draft.id))
                .accessibilityLabel("Task")
                .accessibilityIdentifier("draft.title")
            if !draft.notes.isEmpty || noting {
                TextField("Note", text: Binding(get: { draft.notes }, set: { model.drafts.setNotes(draft.id, $0) }), axis: .vertical)
                    .font(.subheadline)
                    .foregroundStyle(Color.ink2)
                    .lineLimit(1...6)
                    .focused(field, equals: .note(draft.id))
                    .accessibilityLabel("Note")
                    .accessibilityIdentifier("draft.note")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
                .fill(editing ? Color.surface2 : .clear)
                .overlay {
                    if editing {
                        RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).strokeBorder(Color.line2, lineWidth: 1)
                    }
                }
        }
        .padding(.leading, -8)
        .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? nil : 52, alignment: .leading)
        // The whole of the line beside the day takes the tap, not just the words: it edits the title.
        .background {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { field.wrappedValue = .title(draft.id) }
        }
        .animation(.easeOut(duration: Tokens.Motion.fast), value: editing)
    }

    /// A title is one line: Return finishes the edit (as on the web), and lines pasted in join with spaces.
    private var titleBinding: Binding<String> {
        Binding(get: { draft.title }, set: { value in
            let breaks = value.filter(\.isNewline).count
            if breaks == 1, value.count == draft.title.count + 1 {
                field.wrappedValue = nil
                model.drafts.setTitle(draft.id, value.filter { !$0.isNewline })
            } else {
                model.drafts.setTitle(draft.id, value)
            }
        })
    }

    /// The day it goes to: the week ahead, the first day of next week, or any date at all (past ones too).
    private var day: some View {
        let label = DraftDays.label(draft.date, today: today)
        return Menu {
            Picker(selection: Binding(get: { draft.date }, set: { model.drafts.move(draft.id, to: $0) })) {
                ForEach(DraftDays.choices(for: draft.date, today: today)) { choice in
                    Text(choice.label).tag(choice.date)
                }
            } label: {
                Text("Day")
            }
            .pickerStyle(.inline)
            Button("Pick a date…", systemImage: "calendar") {
                // The keyboard goes first, so the calendar has the room above the day.
                field.wrappedValue = nil
                picking = true
            }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Color.ink3)
            }
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(Color.ink)
            .lineLimit(1)
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .frame(minHeight: 28)
            .background(Color.surface, in: RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).strokeBorder(Color.line2, lineWidth: 1) }
            .tapTarget()
        }
        .menuOrder(.fixed)
        .fixedSize()
        .accessibilityLabel("Day")
        .accessibilityValue(label)
        .accessibilityHint("Changes the day")
        .accessibilityIdentifier("draft.day")
        // Above the day: the sheet is the lower half of the screen, so the room for a month is over it.
        .popover(isPresented: $picking, arrowEdge: .bottom) {
            DatePicker("Day", selection: Binding(get: { draft.date.date() }, set: {
                model.drafts.move(draft.id, to: DayKey($0))
                picking = false
            }), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Color.ink)
                .frame(width: 320)
                .padding(8)
                .presentationCompactAdaptation(.popover)
        }
    }

    private var leaveOut: some View {
        VoiceIconButton(symbol: Icon.close, label: "Leave out “\(draft.title)”", size: 28, iconSize: 12) {
            model.drafts.leaveOut(draft.id)
        }
        .accessibilityIdentifier("draft.leaveOut")
    }
}

/// A task just sorted comes in out of a soft blur, settling up 8 points (the web's `summary-in`, 620 ms), the first after
/// 120 ms and each next one 70 ms later; with Reduce Motion it only fades in. Shown once: `done` forgets it.
struct ComingIn: ViewModifier {
    /// Its place among the tasks that came in together; nil once it has been shown.
    let order: Int?
    let done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        let hidden = order != nil && !shown
        content
            .opacity(hidden ? 0 : 1)
            .blur(radius: hidden && !reduceMotion ? 8 : 0)
            .offset(y: hidden && !reduceMotion ? 8 : 0)
            .onAppear {
                guard let order else { return }
                let delay = 0.12 + 0.07 * Double(order)
                withAnimation((reduceMotion ? Motion.out(Tokens.Motion.fast) : Motion.out(0.62)).delay(delay)) {
                    shown = true
                } completion: {
                    done()
                }
            }
    }
}
