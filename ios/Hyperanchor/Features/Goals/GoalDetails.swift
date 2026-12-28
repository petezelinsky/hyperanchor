import SwiftUI
import UIKit

/// The details of an open goal (`DetailsPage` on the web): what it is about, in the person's words, and by when — a
/// slider of soft stops (no rush, around a month ahead … sometime next year) and a calendar for an exact day.
struct GoalDetails: View {
    @Binding var draft: GoalDraft
    let today: DayKey
    let focus: FocusState<GoalSheetField?>.Binding
    /// iPhone: a taller field for the words.
    let phone: Bool
    /// The month to pick the day from is open.
    @Binding var calendar: Bool
    /// On iPhone they are apart: the words under the title, the date under the goal's road.
    var part = Part.both
    /// How far off the date is, is said beside it.
    var far = false
    /// The words are there to be read, and where there are none there is nothing.
    var reads = false
    /// (Under the title they are written on what the title is: paper, or a reached goal's graphite.)
    @Environment(\.goalInks) private var inks

    enum Part { case both, words, when }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if part != .when { if reads { said } else { words } }
            if part != .words { byWhen.padding(.top, part == .when ? 0 : phone ? 20 : 12) }
        }
    }

    @ViewBuilder
    private var said: some View {
        if !draft.notes.isEmpty {
            Text(draft.notes)
                .type(Tokens.Typography.callout)
                .lineSpacing(4)
                .foregroundStyle(part == .words ? inks.ink2 : .ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .textSelection(.enabled)
        }
    }

    @ViewBuilder
    private var words: some View {
        // (On iPhone it asks one thing at a time: what it is, and once that is said, why. Its place is kept: nothing moves.)
        let waits = part == .words && draft.title.isEmpty && draft.notes.isEmpty && focus.wrappedValue != .notes
        Group {
            // The prompt drawn under the field rather than as its own: a field's prompt keeps to one line and this one
            // is a sentence.
            TextField(tr("About the goal"), text: $draft.notes, prompt: Text(verbatim: ""), axis: .vertical)
                .type(Tokens.Typography.callout)
                .lineSpacing(4)
                .foregroundStyle(part == .words ? inks.ink2 : .ink)
                .background(alignment: .topLeading) {
                    if draft.notes.isEmpty {
                        // (On iPhone two words: a goal is a line, and whatever else there is to say can come later.)
                        Text(part == .words ? tr("Why it matters") : tr("Describe the goal: what it looks like when it’s done, and why it matters to you."))
                            .type(Tokens.Typography.callout)
                            .lineSpacing(4)
                            .foregroundStyle(part == .words ? inks.ink3 : .ink3)
                            .fixedSize(horizontal: false, vertical: true)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityHint(tr("Describe the goal: what it looks like when it’s done, and why it matters to you."))
                .focused(focus, equals: .notes)
                .frame(maxWidth: .infinity, minHeight: part == .words ? 22 : phone ? 132 : 120, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture { focus.wrappedValue = .notes }
                .id(GoalSheetField.notes)
                .accessibilityIdentifier("goal.notes")
        }
        .opacity(waits ? 0 : 1)
        .allowsHitTesting(!waits)
        .accessibilityHidden(waits)
        .animation(.easeOut(duration: Tokens.Motion.base), value: waits)
    }

    /// "Around March"; and how far off that is, where no large number says so.
    private var by: String {
        let words = GoalWords.dueLong(draft.due, today: today)
        guard far, let left = draft.due.due?.days(since: today), left > 0 else { return words }
        return "\(words), \(RoadmapWords.distance(left))"
    }

    private var byWhen: some View {
        let stops = GoalMath.dueStops(today: today)
        let stop = GoalMath.stopOf(draft.due, today: today)
        let exact = draft.due.kind == .day
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                PartName(name: tr("By when"))
                Spacer(minLength: 8)
                Text(by)
                    .type(Tokens.Typography.footnote, weight: .medium)
                    .monospacedDigit()
                    .foregroundStyle(.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Button {
                    calendar = true
                } label: {
                    LineGlyph(.calendar)
                        .foregroundStyle(calendar ? .ink : .ink2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -12)
                .accessibilityLabel(tr("Pick a day"))
                .accessibilityIdentifier("goal.calendar")
                .popover(isPresented: $calendar) {
                    // A deadline gone by: the month to pick a new day in is this one, not the one where every day is gone.
                    GoalDayPicker(day: exact ? draft.due.due : nil, around: max(draft.due.due ?? today, today), today: today, phone: phone) { day in
                        draft.due = GoalMath.Due(day, .day)
                        Task {
                            try? await Task.sleep(for: .milliseconds(180))
                            calendar = false
                        }
                    } onClear: {
                        // Without its day the deadline is rough again: the stop the slider stands on.
                        draft.due = stops[stop]
                    }
                }
            }
            GoalDueSlider(count: stops.count, stop: stop, exact: exact, value: GoalWords.dueLong(draft.due, today: today)) { i in
                draft.due = stops[i]
            }
        }
    }
}

/// "By when": a thin line with a mark at each stop and a ring on the one picked. Tap anywhere along it or slide sideways:
/// a finger that rests on it, or sets off up or down, scrolls the page and changes nothing. Faded while an exact day is
/// picked (moving it makes the deadline rough again).
struct GoalDueSlider: View {
    let count: Int
    let stop: Int
    let exact: Bool
    /// The deadline in words, for VoiceOver.
    let value: String
    let onPick: (Int) -> Void
    @State private var width: CGFloat = 0
    @State private var held = false

    var body: some View {
        let travel = max(1, width - 16)
        ZStack(alignment: .leading) {
            Capsule()
                .fill(.line2)
                .frame(height: 2)
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(.line2)
                    .frame(width: 2, height: 4)
                    .offset(x: 7 + CGFloat(i) / CGFloat(max(1, count - 1)) * travel)
            }
            Circle()
                .fill(.elevated)
                .overlay(Circle().strokeBorder(.ink, lineWidth: 1.5))
                .frame(width: 16, height: 16)
                .elevation(Tokens.Shadow.lift, in: Circle())
                .scaleEffect(held ? 1.15 : 1)
                .offset(x: CGFloat(stop) / CGFloat(max(1, count - 1)) * travel)
                .animation(.easeOut(duration: Tokens.Motion.fast), value: stop)
                .animation(.easeOut(duration: Tokens.Motion.fast), value: held)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .opacity(exact ? 0.45 : 1)
        .animation(.easeOut(duration: Tokens.Motion.base), value: exact)
        .overlay {
            PointerPad(scrubs: true, holds: false) { event in
                switch event {
                case .tap(let point): pick(at: point.x, of: travel)
                case .hold(let point):
                    held = true
                    pick(at: point.x, of: travel)
                case .lift: held = false
                case .down, .up, .hover, .leave, .away: break
                }
            }
        }
        .sensoryFeedback(.selection, trigger: stop)
        .accessibilityElement()
        .accessibilityLabel(tr("By when"))
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onPick(min(count - 1, stop + 1))
            case .decrement: onPick(max(0, stop - 1))
            @unknown default: break
            }
        }
        .accessibilityIdentifier("goal.byWhen")
    }

    /// The stop nearest to `x` on the line.
    private func pick(at x: CGFloat, of travel: CGFloat) {
        let i = Int(((x - 8) / travel * CGFloat(count - 1)).rounded())
        let picked = min(count - 1, max(0, i))
        if picked != stop || exact { onPick(picked) }
    }
}

/// The month to pick a goal's exact day from: the same calendar as Tasks' (`CalendarMonth`), with days gone by out of
/// reach. Under it the day picked in words and Clear date, or a word that a rough deadline is fine. iPhone: a glass
/// sheet as tall as it is; iPad: a popover beside the button.
struct GoalDayPicker: View {
    let day: DayKey?
    let around: DayKey
    let today: DayKey
    let phone: Bool
    let onPick: (DayKey) -> Void
    let onClear: () -> Void
    @State private var height: CGFloat = 460

    var body: some View {
        VStack(spacing: 12) {
            CalendarMonth(picked: day, today: today, around: around, large: phone, earliest: today, onPick: onPick)
            HStack(spacing: 12) {
                Text(day.map { GoalWords.dueLong(GoalMath.Due($0, .day), today: today) } ?? tr("Pick a day, or keep it rough"))
                    .type(phone ? Tokens.Typography.callout : Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
                Spacer(minLength: 0)
                if day != nil {
                    Button(tr("Clear date"), action: onClear)
                        .buttonStyle(SecondaryButtonStyle(compact: true))
                        .accessibilityIdentifier("goal.clearDate")
                }
            }
            .padding(.leading, 8)
            .frame(minHeight: 44)
        }
        .padding(.horizontal, phone ? 20 : 16)
        .padding(.top, phone ? 20 : 16)
        .padding(.bottom, phone ? 20 : 16)
        .frame(width: phone ? nil : 340)
        // Its own height, whatever the sheet offers, for the sheet to be that tall.
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .frame(maxHeight: phone ? .infinity : nil, alignment: .top)
        .fittedSheet(height: height)
        .presentationCompactAdaptation(.sheet)
    }
}
