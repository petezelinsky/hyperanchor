import SwiftUI

/// Pages that aren't open here yet: Goals and the Roadmap. Each says in a few lines what it will be, and shows it with a
/// quiet example that can't be touched. One centered column on the page's white.
struct ComingSoon: View {
    let page: Router.Page

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var height: CGFloat = 0
    @State private var shown = false

    var body: some View {
        let compact = sizeClass == .compact
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SoonTag()
                switch page {
                case .roadmap: RoadmapPreview()
                default: GoalsPreview()
                }
            }
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 8)
            .frame(maxWidth: 600 - 2 * (compact ? 20 : 32), alignment: .leading)
            .padding(.horizontal, compact ? 20 : 32)
            .padding(.top, compact ? 48 : min(height * 0.12, 120))
            .padding(.bottom, 64)
            .frame(maxWidth: .infinity)
        }
        .background(.surface)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        .onAppear {
            withAnimation(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { shown = true }
        }
    }
}

/// The title of a Soon page: 28 points, semibold, tight.
private struct SoonTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(.title, weight: .semibold))
            .tracking(-0.62)
            .foregroundStyle(.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 16)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SoonLead: View {
    let text: String

    var body: some View {
        Text(text)
            .type(Tokens.Typography.callout)
            .foregroundStyle(.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 520, alignment: .leading)
            .padding(.top, 12)
    }
}

extension View {
    /// The example's card: white, a hairline edge and the faintest shadow.
    fileprivate func exampleCard() -> some View {
        background(.surface, in: RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous).strokeBorder(.line2, lineWidth: 1))
            .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
    }
}

// MARK: - Roadmap

/// "One road to every goal.": the goals on one map, each in its own lane rising from today to the month it's due; the
/// one in hand drawn in ink.
private struct RoadmapPreview: View {
    /// From the top: the goal, how many months from now it's due, whether it's the one in hand.
    private static let goals: [(name: String, month: Int, now: Bool)] = [
        ("Lisbon fund", 5, false),
        ("Half-marathon", 4, false),
        ("10 dishes", 3, false),
        ("Portfolio site", 2, true),
    ]
    private static let months = ["Today", "Jan", "Feb", "Mar", "Apr", "May"]
    private static let row: CGFloat = 34

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SoonTitle(text: "One road to every goal.")
            SoonLead(text: "Every goal has its lane on one map. Where the plan runs out, Claude suggests the next steps.")
            map
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .exampleCard()
                .padding(.top, 36)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Example: four goals on one map, from today up. Portfolio site, in hand, due in February. 10 dishes in March. Half-marathon in April. Lisbon fund in May.")
        }
    }

    /// The months up the left side, today at the foot with its line across, and a lane to each goal.
    private var map: some View {
        let goals = Self.goals
        let months = Self.months
        let row = Self.row
        return Canvas { context, size in
            let foot = size.height - row / 2
            for (i, month) in months.enumerated() {
                let label = Text(month)
                    .font(.caption2.weight(i == 0 ? .semibold : .regular))
                    .foregroundStyle(i == 0 ? Color.ink : Color.ink3)
                context.draw(label, at: CGPoint(x: 0, y: foot - CGFloat(i) * row), anchor: .leading)
            }
            var today = Path()
            today.move(to: CGPoint(x: 44, y: foot))
            today.addLine(to: CGPoint(x: size.width, y: foot))
            context.stroke(today, with: .color(Color.line2), lineWidth: 1)

            let ring: CGFloat = 60 + CGFloat(goals.count) * 12 + 14
            for (j, goal) in goals.enumerated() {
                let x: CGFloat = 60 + CGFloat(j) * 12
                let top = foot - CGFloat(goal.month) * row
                var lane = Path()
                lane.move(to: CGPoint(x: x, y: foot))
                lane.addLine(to: CGPoint(x: x, y: top + 6))
                lane.addQuadCurve(to: CGPoint(x: x + 6, y: top), control: CGPoint(x: x, y: top))
                lane.addLine(to: CGPoint(x: ring - 6, y: top))
                context.stroke(lane, with: .color(goal.now ? Color.ink : Color.ink4),
                               style: StrokeStyle(lineWidth: goal.now ? 2 : 1, lineCap: .round, lineJoin: .round))
                let circle = Path(ellipseIn: CGRect(x: ring - 5, y: top - 5, width: 10, height: 10))
                context.stroke(circle, with: .color(goal.now ? Color.ink : Color.ink3), lineWidth: goal.now ? 2 : 1.25)
                if goal.now {
                    context.fill(Path(ellipseIn: CGRect(x: ring - 2, y: top - 2, width: 4, height: 4)), with: .color(Color.ink))
                }
                let title = Text(goal.name)
                    .font(.footnote.weight(goal.now ? .semibold : .regular))
                    .foregroundStyle(goal.now ? Color.ink : Color.ink2)
                context.draw(title, at: CGPoint(x: ring + 12, y: top), anchor: .leading)
            }
        }
        .frame(height: row * CGFloat(months.count))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

// MARK: - Goals

private struct GoalsPreview: View {
    private static let ideas = ["Spanish B1 by June 24", "Marathon on October 11", "Read 24 books this year"]

    var body: some View {
        SoonTitle(text: "Goals, step by step.")
        SoonLead(text: "A goal is a card with steps. Tap a step and it becomes a task. A task done ticks the step, and once a week there is a check-in.")

        // An example goal, as the page will show it.
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("A week in Lisbon")
                        .type(Tokens.Typography.callout, weight: .semibold)
                        .foregroundStyle(.ink)
                    Text("By May 18 · check-in on Sunday")
                        .type(Tokens.Typography.footnote)
                        .foregroundStyle(.ink3)
                }
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    ProgressRing(value: 0.5, size: 14, lineWidth: 1.75)
                    Text("2 of 4")
                        .type(Tokens.Typography.footnote)
                        .foregroundStyle(.ink3)
                        .monospacedDigit()
                }
                .fixedSize()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .hairline()
            VStack(spacing: 0) {
                SoonGoalStepRow(state: .done, title: "Flights booked")
                SoonGoalStepRow(state: .done, title: "A room in Alfama")
                SoonGoalStepRow(state: .now, title: "Days planned", note: "3 of 5")
                SoonGoalStepRow(state: .todo, title: "Packing list", last: true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .exampleCard()
        .padding(.top, 36)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Example: a week in Lisbon, by May 18, check-in on Sunday. 2 of 4 steps done: Flights booked, done. A room in Alfama, done. Days planned, 3 of 5. Packing list.")

        Text("Also good as a goal")
            .type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
            .padding(.top, 32)
        ChipFlow(spacing: 8) {
            ForEach(Self.ideas, id: \.self) { idea in
                Text(idea)
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink2)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 32)
                    .overlay(Capsule().strokeBorder(.line2, lineWidth: 1))
            }
        }
        .padding(.top, 10)
        .accessibilityElement(children: .combine)
    }
}

private struct SoonGoalStepRow: View {
    enum Kind { case done, now, todo }
    let state: Kind
    let title: String
    var note: String?
    var last = false

    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            Group {
                switch state {
                case .done:
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(palette.accent)
                        .overlay {
                            Checkmark()
                                .stroke(palette.onAccent, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                                .frame(width: 13, height: 13)
                        }
                case .now:
                    ProgressRing(value: 0.6, size: 18, lineWidth: 2)
                case .todo:
                    RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.checkRing, lineWidth: 1.5)
                }
            }
            .frame(width: 18, height: 18)
            Text(title)
                .type(Tokens.Typography.body)
                .foregroundStyle(state == .done ? .ink3 : .ink)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let note {
                Text(note)
                    .type(Tokens.Typography.footnote)
                    .foregroundStyle(.ink3)
                    .monospacedDigit()
            }
        }
        .frame(minHeight: 44)
        .overlay(alignment: .bottom) {
            if !last { Rectangle().fill(.line).frame(height: 1) }
        }
    }
}

/// Chips that wrap onto the next line when the row is full.
private struct ChipFlow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map { $0.width }.max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for i in row.items {
                let size = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += min(size.width, bounds.width) + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for i in subviews.indices {
            let size = subviews[i].sizeThatFits(.unspecified)
            let w = min(size.width, width)
            if !current.items.isEmpty && current.width + spacing + w > width {
                rows.append(current)
                current = ([], 0, 0)
            }
            current.width += (current.items.isEmpty ? 0 : spacing) + w
            current.height = max(current.height, size.height)
            current.items.append(i)
        }
        if !current.items.isEmpty { rows.append(current) }
        return rows
    }
}
