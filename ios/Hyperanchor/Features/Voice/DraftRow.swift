import SwiftUI

/// One task to add: its title (and note) to reword in place, its day, and a way to leave it out. In the window (the
/// list on iPhone) a line of the list; under the sky (iPad) a card of its own, which can arrive from the words said
/// (`entrance`) and says where its title and day are (`places`), so those words can fly to them.
struct DraftRow: View {
    enum Style {
        /// A line of the window's list.
        case list
        /// A card under the sky.
        case card
    }

    let model: SpeakModel
    let draft: TaskDraft
    let today: DayKey
    var style = Style.list
    /// The last line of the list: the footer's own line is under it.
    var last = false
    /// How it comes into sight under the sky.
    var entrance = RowEntrance()
    /// Where its title and day are, for the words said to fly to.
    var places: LandingPlaces?

    @Environment(\.dynamicTypeSize) private var typeSize
    @FocusState private var field: Field?
    @State private var picking = false

    private enum Field: Hashable { case title, note }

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
                HStack(spacing: style == .card ? 4 : 8) {
                    words
                    day
                    leaveOut
                }
            }
        }
        .padding(.leading, style == .card ? 6 : 20)
        .padding(.trailing, style == .card ? 8 : 6)
        .padding(.vertical, style == .card ? 6 : 0)
        .frame(minHeight: style == .card ? 50 : 52)
        .background {
            if style == .card {
                // (a card on the plain screen, as the web's: a white face with a hairline)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.surface)
                    .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.line, lineWidth: 1) }
                    .entering(entrance, part: .card)
            }
        }
        .overlay(alignment: .bottom) {
            if style == .list, !last { Rectangle().fill(Color.line).frame(height: 1) }
        }
        .entering(entrance, part: .row)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Leave out") { model.drafts.leaveOut(draft.id) }
    }

    /// The title, and the note under it when there is one (or while it's being written).
    private var words: some View {
        let editing = field != nil
        return VStack(alignment: .leading, spacing: 2) {
            TextField("Task", text: titleBinding, axis: .vertical)
                .font(.callout)
                .foregroundStyle(Color.ink)
                .submitLabel(.done)
                .focused($field, equals: .title)
                .accessibilityLabel("Task")
                .accessibilityIdentifier("draft.title")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SkySpace.name)) } action: { rect in
                    places?.titles[draft.id] = rect
                }
                .entering(entrance, part: .title)
            if !draft.notes.isEmpty || field == .note {
                TextField("Note", text: Binding(get: { draft.notes }, set: { model.drafts.setNotes(draft.id, $0) }), axis: .vertical)
                    .font(.subheadline)
                    .foregroundStyle(Color.ink2)
                    .lineLimit(1...6)
                    .focused($field, equals: .note)
                    .accessibilityLabel("Note")
                    .accessibilityIdentifier("draft.note")
                    .entering(entrance, part: .rest)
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
        .padding(.leading, style == .list ? -8 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.easeOut(duration: Tokens.Motion.fast), value: editing)
    }

    /// A title is one line: Return finishes the edit (as on the web), and lines pasted in join with spaces.
    private var titleBinding: Binding<String> {
        Binding(get: { draft.title }, set: { value in
            let breaks = value.filter(\.isNewline).count
            if breaks == 1, value.count == draft.title.count + 1 {
                field = nil
                model.drafts.setTitle(draft.id, value.filter { !$0.isNewline })
            } else {
                model.drafts.setTitle(draft.id, value)
            }
        })
    }

    /// The day it goes to: the week ahead, the first day of next week, or any date. In the window a small outlined
    /// button; on a card plain words, as on the web's computer.
    private var day: some View {
        let label = DraftDays.label(draft.date, today: today)
        let card = style == .card
        return Menu {
            Picker(selection: Binding(get: { draft.date }, set: { model.drafts.move(draft.id, to: $0) })) {
                ForEach(DraftDays.choices(for: draft.date, today: today)) { choice in
                    Text(choice.label).tag(choice.date)
                }
            } label: {
                Text("Day")
            }
            .pickerStyle(.inline)
            Button("Pick a date…", systemImage: "calendar") { picking = true }
        } label: {
            HStack(spacing: 4) {
                Text(label)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(SkySpace.name)) } action: { rect in
                        places?.days[draft.id] = rect
                    }
                    .entering(entrance, part: .day)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.ink3)
                    .entering(entrance, part: .rest)
            }
            .font(.token(Tokens.Typography.footnote, weight: .medium))
            .foregroundStyle(card ? Color.ink2 : .ink)
            .lineLimit(1)
            .padding(.leading, card ? 8 : 10)
            .padding(.trailing, 8)
            .frame(minHeight: 28)
            .background {
                if !card {
                    RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
                        .fill(Color.surface)
                        .overlay { RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous).strokeBorder(Color.line2, lineWidth: 1) }
                }
            }
            .tapTarget()
        }
        .menuOrder(.fixed)
        .fixedSize()
        .accessibilityLabel("Day")
        .accessibilityValue(label)
        .accessibilityHint("Changes the day")
        .accessibilityIdentifier("draft.day")
        .popover(isPresented: $picking, arrowEdge: .top) {
            DatePicker("Day", selection: Binding(get: { draft.date.date() }, set: {
                model.drafts.move(draft.id, to: DayKey($0))
                picking = false
            }), in: today.date()..., displayedComponents: .date)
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
        .entering(entrance, part: .rest)
        .accessibilityIdentifier("draft.leaveOut")
    }
}

/// How a row under the sky comes into sight (`SkyStage`): hidden while its words are about to fly (`shown` false),
/// then each of its parts at its own moment.
struct RowEntrance: Equatable {
    enum Kind: Equatable {
        /// At once.
        case plain
        /// Its words fly in from where they were said: the card settles around them at `settle`, the rest a moment
        /// later; the title (and the day) take over from what flew in at `title` (`day`), or, where nothing flew, fade
        /// in with the rest.
        case land(settle: Double, title: Double?, day: Double?)
        /// Typed: the row comes into focus, `delay` after the one before.
        case typed(delay: Double)
        /// It was there before: it fades back in as the new ones land.
        case before
    }

    var shown = true
    var kind = Kind.plain

    /// The parts of a row that come into sight on their own.
    enum Part {
        case row, card, title, day, rest
    }

    /// How `part` comes in: nil where it doesn't move on its own (it comes with the row).
    func animation(for part: Part) -> Animation? {
        switch (kind, part) {
        case (.before, .row):
            return .easeInOut(duration: 0.4).delay(0.56)
        case (.typed(let delay), .row):
            return .timingCurve(0.2, 0.8, 0.2, 1, duration: 0.62).delay(delay)
        case (.land(let settle, _, _), .card):
            return .easeInOut(duration: 0.4).delay(settle)
        case (.land(let settle, _, _), .rest):
            return .easeInOut(duration: 0.35).delay(settle + 0.08)
        case (.land(let settle, let title, _), .title):
            return Self.handOver(title, settle: settle)
        case (.land(let settle, _, let day), .day):
            return Self.handOver(day, settle: settle)
        default:
            return nil
        }
    }

    /// What flew in hands over at `at`, at once; with nothing flown, the part fades in with the rest.
    private static func handOver(_ at: Double?, settle: Double) -> Animation {
        guard let at else { return .easeInOut(duration: 0.35).delay(settle + 0.08) }
        return .linear(duration: 0.01).delay(at)
    }

    /// Whether `part` shows (the row's own part decides for all of them while it is hidden).
    func visible(_ part: Part) -> Bool {
        switch kind {
        case .plain, .before, .typed:
            return part == .row ? shown : true
        case .land:
            return part == .row ? true : shown
        }
    }
}

private extension View {
    /// `part` of a row coming into sight as `entrance` says.
    func entering(_ entrance: RowEntrance, part: RowEntrance.Part) -> some View {
        let on = entrance.visible(part)
        let focusing: Bool
        if case .typed = entrance.kind, part == .row { focusing = true } else { focusing = false }
        return opacity(on ? 1 : 0)
            .blur(radius: focusing && !on ? 8 : 0)
            .offset(y: focusing && !on ? 8 : 0)
            .animation(entrance.animation(for: part), value: entrance.shown)
    }
}

/// Where the words said and the rows they become are on the screen (in `SkyStage`'s space), kept up to date as they
/// move without redrawing anything: read as the words take off and while they fly.
@MainActor
final class LandingPlaces {
    var words: [Int: CGRect] = [:]
    var titles: [UUID: CGRect] = [:]
    var days: [UUID: CGRect] = [:]
}

/// The coordinate space of Speak's sky screen.
enum SkySpace {
    static let name = "speak.sky"
}
