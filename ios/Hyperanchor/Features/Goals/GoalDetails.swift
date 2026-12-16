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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The prompt drawn under the field rather than as its own: a field's prompt keeps to one line and this one
            // is a sentence.
            TextField("About the goal", text: $draft.notes, prompt: Text(verbatim: ""), axis: .vertical)
                .type(Tokens.Typography.callout)
                .lineSpacing(4)
                .foregroundStyle(.ink)
                .background(alignment: .topLeading) {
                    if draft.notes.isEmpty {
                        Text("Describe the goal: what it looks like when it’s done, and why it matters to you.")
                            .type(Tokens.Typography.callout)
                            .lineSpacing(4)
                            .foregroundStyle(.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityHint("Describe the goal: what it looks like when it’s done, and why it matters to you.")
                .focused(focus, equals: .notes)
                .frame(maxWidth: .infinity, minHeight: phone ? 132 : 120, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture { focus.wrappedValue = .notes }
                .id(GoalSheetField.notes)
                .accessibilityIdentifier("goal.notes")
            byWhen
                .padding(.top, phone ? 20 : 12)
        }
    }

    private var byWhen: some View {
        let stops = GoalMath.dueStops(today: today)
        let stop = GoalMath.stopOf(draft.due, today: today)
        let exact = draft.due.kind == .day
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                Text("By when")
                    .type(Tokens.Typography.caption, weight: .medium)
                    .foregroundStyle(.ink2)
                Spacer(minLength: 8)
                Text(GoalWords.dueLong(draft.due, today: today))
                    .type(Tokens.Typography.footnote, weight: .medium)
                    .foregroundStyle(.ink)
                    .multilineTextAlignment(.trailing)
                Button {
                    calendar = true
                } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 16))
                        .foregroundStyle(calendar ? .ink : .ink2)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, -12)
                .accessibilityLabel("Pick a day")
                .accessibilityIdentifier("goal.calendar")
                .popover(isPresented: $calendar) {
                    GoalDayPicker(day: exact ? draft.due.due : nil, around: draft.due.due ?? today, today: today, phone: phone) { day in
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

/// "By when": a thin line with a mark at each stop and a ring on the one picked. Tap or drag anywhere along it. Faded
/// while an exact day is picked (moving it makes the deadline rough again).
struct GoalDueSlider: View {
    let count: Int
    let stop: Int
    let exact: Bool
    /// The deadline in words, for VoiceOver.
    let value: String
    let onPick: (Int) -> Void
    @State private var width: CGFloat = 0
    @GestureState private var held = false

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
        .gesture(
            DragGesture(minimumDistance: 0)
                .updating($held) { _, held, _ in held = true }
                .onChanged { v in
                    let i = Int(((v.location.x - 8) / travel * CGFloat(count - 1)).rounded())
                    let picked = min(count - 1, max(0, i))
                    if picked != stop || exact { onPick(picked) }
                }
        )
        .sensoryFeedback(.selection, trigger: stop)
        .accessibilityElement()
        .accessibilityLabel("By when")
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
}

/// The month to pick a goal's exact day from: the system's calendar, with days gone by out of reach. Under it the day
/// picked in words and Clear date, or a word that a rough deadline is fine. iPhone: a sheet as tall as it is; iPad: a
/// popover beside the button.
struct GoalDayPicker: View {
    let day: DayKey?
    let around: DayKey
    let today: DayKey
    let phone: Bool
    let onPick: (DayKey) -> Void
    let onClear: () -> Void
    @State private var height: CGFloat = 460

    var body: some View {
        VStack(spacing: 0) {
            GoalCalendar(day: day, around: around, today: today, onPick: onPick)
                .padding(.horizontal, 8)
            HStack(spacing: 12) {
                Text(day.map { GoalWords.dueLong(GoalMath.Due($0, .day), today: today) } ?? "Pick a day, or keep it rough")
                    .foregroundStyle(.ink2)
                Spacer(minLength: 0)
                if day != nil {
                    Button("Clear date", action: onClear)
                        .fontWeight(.medium)
                        .foregroundStyle(.ink)
                        .underline(color: .ink4)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("goal.clearDate")
                }
            }
            .type(Tokens.Typography.caption)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .hairline(.top)
            .padding(.bottom, phone ? 8 : 0)
        }
        .frame(width: phone ? nil : 340)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .presentationDetents([.height(height)])
        .presentationBackground(.elevated)
        .presentationCompactAdaptation(.sheet)
    }
}

/// `UICalendarView`: one day picked or none, nothing before today, weeks from the person's first day.
private struct GoalCalendar: UIViewRepresentable {
    let day: DayKey?
    let around: DayKey
    let today: DayKey
    let onPick: (DayKey) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIView(context: Context) -> UICalendarView {
        let view = UICalendarView()
        var calendar = Calendar(identifier: .gregorian)
        calendar.firstWeekday = DayKey.weekStart + 1
        calendar.timeZone = .current
        view.calendar = calendar
        view.locale = Locale(identifier: "en_US")
        view.tintColor = Tokens.ink.uiColor
        view.availableDateRange = DateInterval(start: today.date(calendar: calendar), end: .distantFuture)
        let selection = UICalendarSelectionSingleDate(delegate: context.coordinator)
        selection.selectedDate = day.map { Self.components($0) }
        view.selectionBehavior = selection
        view.visibleDateComponents = Self.components(day ?? around)
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    func updateUIView(_ view: UICalendarView, context: Context) {
        context.coordinator.onPick = onPick
        guard let selection = view.selectionBehavior as? UICalendarSelectionSingleDate else { return }
        let now = day.map { Self.components($0) }
        if selection.selectedDate?.year != now?.year || selection.selectedDate?.month != now?.month || selection.selectedDate?.day != now?.day {
            selection.setSelected(now, animated: true)
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UICalendarView, context: Context) -> CGSize? {
        let width = proposal.width ?? 340
        let fitted = uiView.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                    withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        return CGSize(width: width, height: fitted.height)
    }

    static func components(_ day: DayKey) -> DateComponents {
        DateComponents(calendar: Calendar(identifier: .gregorian), year: day.year, month: day.month, day: day.day)
    }

    @MainActor
    final class Coordinator: NSObject, UICalendarSelectionSingleDateDelegate {
        var onPick: (DayKey) -> Void

        init(onPick: @escaping (DayKey) -> Void) {
            self.onPick = onPick
        }

        func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
            guard let c = dateComponents, let year = c.year, let month = c.month, let day = c.day else { return }
            onPick(DayKey(year: year, month: month, day: day))
        }
    }
}
