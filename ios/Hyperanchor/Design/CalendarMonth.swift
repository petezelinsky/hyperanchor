import SwiftUI

/// The month to pick a day from, one look everywhere (Tasks' day, a goal's deadline): the month and year with the glass
/// arrows, the weekday letters, and round days. Today is a filled circle, another day picked an outlined one; with `busy`,
/// days with something still to do are dark and the rest quiet. Days before `earliest` are out of reach. Every month takes the same
/// room, whether four, five or six weeks share it: the arrows stay under the finger that turns them, however long it does.
struct CalendarMonth: View {
    let picked: DayKey?
    let today: DayKey
    /// The month shown first.
    let around: DayKey
    /// iPhone: bigger days, for a finger and for reading in a sheet — the sizes of iOS's own calendar (the month 20 pt
    /// semibold, the weekdays 13, the days 20 in 44-point circles).
    var large = false
    var earliest: DayKey?
    var busy: ((DayKey) -> Bool)?
    /// The month on screen changed (its first and last days shown, for loading what they hold).
    var onMonth: ((DayKey, DayKey) -> Void)?
    let onPick: (DayKey) -> Void
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month: DayKey?
    /// What the weeks share.
    private var weeks: CGFloat { large ? 276 : 222 }

    var body: some View {
        let shown = month ?? around.startOfMonth
        let grid = Dates.monthGrid(year: shown.year, month: shown.month)
        let letters = Dates.weekdayNames(.least)
        let canGoBack = earliest.map { shown > $0.startOfMonth } ?? true
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                (Text(Dates.months[shown.month - 1]).fontWeight(.semibold) + Text(" \(String(shown.year))").foregroundStyle(.ink3))
                    .font(.token(large ? Tokens.Typography.title2 : Tokens.Typography.body))
                    .foregroundStyle(.ink)
                    .contentTransition(.numericText())
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                StepperArrows(prevLabel: tr("Previous month"), nextLabel: tr("Next month"), prevDisabled: !canGoBack,
                              onPrev: { turn(-1) }, onNext: { turn(1) })
                    // (Held down, an arrow goes on through the months.)
                    .buttonRepeatBehavior(.enabled)
            }
            .padding(.leading, 8)
            .frame(minHeight: 44)

            HStack(spacing: 0) {
                ForEach(letters.indices, id: \.self) { i in
                    Text(letters[i])
                        .font(.token(large ? Tokens.Typography.footnote : Tokens.Typography.caption2, weight: .semibold))
                        .tracking(large ? 0 : 0.22)
                        .foregroundStyle(.ink3)
                        .frame(maxWidth: .infinity, minHeight: large ? 28 : 24)
                }
            }
            .padding(.top, large ? 12 : 8)
            .accessibilityHidden(true)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 0) {
                ForEach(0..<(grid.rows * 7), id: \.self) { i in
                    let day = grid.start.adding(days: i)
                    cell(day, inMonth: day.month == shown.month, high: weeks / CGFloat(grid.rows))
                }
            }
            .frame(height: weeks, alignment: .top)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .onChange(of: shown, initial: true) { _, _ in onMonth?(grid.start, grid.end) }
    }

    /// (From the month that is there by then: a held arrow asks again and again.)
    private func turn(_ by: Int) {
        let next = (month ?? around.startOfMonth).addingMonths(by)
        if by < 0, let earliest, next < earliest.startOfMonth { return }
        withAnimation(Motion.choose(.snappy(duration: 0.25), reduceMotion: reduceMotion)) { month = next }
    }

    private func cell(_ day: DayKey, inMonth: Bool, high: CGFloat) -> some View {
        let isToday = day == today
        let isPicked = day == picked
        let gone = earliest.map { day < $0 } ?? false
        let hasWork = busy?(day) ?? true
        let tile: CGFloat = large ? 44 : 34
        let ink: Color = isToday ? Color.onPrimary
            : gone ? .ink4
            : isPicked ? .ink
            : !inMonth ? .ink3
            : hasWork ? .ink : .ink2
        return Button {
            onPick(day)
        } label: {
            Text(verbatim: "\(day.day)")
                .font(.token(large ? Tokens.Typography.title2 : Tokens.Typography.footnote,
                             weight: isToday || isPicked ? .semibold : hasWork && inMonth && busy != nil ? .medium : .regular))
                .monospacedDigit()
                .foregroundStyle(ink)
                .frame(width: tile, height: tile)
                .background {
                    if isToday {
                        Circle().fill(Color.primaryFill)
                    } else if isPicked {
                        Circle().strokeBorder(.ink, lineWidth: 1.5)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: high)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(gone)
        .accessibilityLabel(isToday ? tr("Today, {date}", ["date": Dates.midSentence(Dates.long(day))]) : Dates.long(day))
        .accessibilityValue(busy != nil && hasWork ? tr("Tasks left") : "")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("day.\(day.description)")
    }
}
