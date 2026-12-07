import SwiftUI

/// The next step, as the map tells it (RoadmapView.tsx): the next task towards a goal, or a step the AI suggested, or
/// what to do without one. Its words open the day in Tasks (or Goals, for a person without a goal); one of today's tasks
/// can be ticked off from here.
struct RoadmapNextStep: Equatable {
    enum Go: Equatable {
        case day(DayKey)
        case goals
    }

    /// The task's or the step's id: new words come in when it changes.
    var key: String
    var title: String
    /// "Next step · Today · Half-marathon": the parts, empty ones left out.
    var sub: [String]
    var go: Go
    /// The task to tick off: one of today's.
    var tick: String?
    /// It is a task or a step, so its words open it in Tasks.
    var opens: Bool

    init(_ W: RoadmapWorld) {
        tick = nil
        opens = true
        switch W.next {
        case .task(let item)?:
            key = item.id
            title = item.title.isEmpty ? "Untitled" : item.title
            sub = ["Next step", RoadmapWords.relDay(item.n, now: W.NOW), item.goal.flatMap { W.goals[$0]?.title } ?? ""]
            go = .day(DayKey(ordinal: item.n))
            if item.n == W.NOW { tick = item.id }
        case .step(let step, let n)?:
            key = step.id
            title = step.title
            sub = ["Suggested step", RoadmapWords.relDay(n, now: W.NOW), W.goals[step.goalId]?.title ?? ""]
            go = .day(step.day)
        case nil:
            key = "none"
            title = "No step planned yet"
            opens = false
            if W.goals.values.contains(where: { !$0.reached }) {
                sub = ["Plan a step towards a goal in Tasks"]
                go = .day(DayKey(ordinal: W.NOW))
            } else {
                sub = ["Set a goal, and the way to it shows here"]
                go = .goals
            }
        }
        sub = sub.filter { !$0.isEmpty }
    }
}

/// How today goes, under the next step: done of all, and the nearest goal with a date.
struct RoadmapToday: Equatable {
    var done: Int
    var all: Int
    /// The nearest goal ahead with a date, and the days to it.
    var goal: String?
    var days = 0

    init(_ W: RoadmapWorld) {
        let td = W.day(W.NOW)
        done = td.done
        all = td.done + td.open
        if let dest = W.dest, let due = dest.due {
            goal = dest.name
            days = due - W.NOW
        }
    }
}

/// The next step over the road (`.rm-banner`): the app's black in both themes with a light in its top right corner; a
/// box to tick one of today's tasks off (or an arrow up the road), and the step's words.
struct RoadmapBanner: View {
    let next: RoadmapNextStep
    let wide: Bool
    let reduceMotion: Bool
    let onTick: @MainActor (String) -> Void
    let onGo: @MainActor (RoadmapNextStep.Go) -> Void
    @RoadmapTextScale private var scale: CGFloat
    @State private var ticks = 0

    var body: some View {
        let corner: CGFloat = wide ? 22 : 20
        let lead: CGFloat = wide ? 48 : 44
        HStack(spacing: 0) {
            if let id = next.tick {
                Button {
                    ticks += 1
                    onTick(id)
                } label: {
                    Color.clear.frame(width: lead, height: lead)
                }
                .buttonStyle(RoadmapTickStyle())
                .accessibilityLabel("Mark as done")
            } else {
                RoadmapGlyph.up
                    .stroke(Tokens.bannerInk.color.opacity(0.9), style: StrokeStyle(lineWidth: 2 * 22 / 24, lineCap: .round, lineJoin: .round))
                    .frame(width: 22, height: 22)
                    .frame(width: lead, height: lead)
                    .accessibilityHidden(true)
            }
            Button { onGo(next.go) } label: { words }
                .buttonStyle(.plain)
                .accessibilityHint(next.opens ? "Open in Tasks" : "")
                .id(next.key)
                .transition(.asymmetric(insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)), removal: .identity))
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        // 68 points (60 on a phone), taller only for larger text
        .frame(height: max(wide ? 68 : 60, (wide ? 43 : 41) * scale + 16))
        .background { RoadmapBannerGround() }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(Tokens.bannerEdge.color, lineWidth: 1) }
        .elevation(Tokens.Shadow.map, cornerRadius: corner)
        .animation(reduceMotion ? Motion.reduced : Motion.out(0.32), value: next.key)
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.8), trigger: ticks)
    }

    private var words: some View {
        let size: CGFloat = wide ? 18 : 16
        return VStack(alignment: .leading, spacing: 1) {
            Text(next.title)
                .font(.system(size: size * scale, weight: .semibold))
                .tracking(-0.015 * size)
                .foregroundStyle(Tokens.bannerInk.color)
                .lineLimit(1)
            RoadmapDotted(parts: next.sub, gap: 7)
                .font(.system(size: (wide ? 13 : 12.5) * scale))
                .foregroundStyle(Tokens.bannerInk2.color)
        }
        .padding(.leading, 4)
        .padding(.trailing, 14)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
    }
}

/// The banner's ground: from its top to its bottom, and a soft light from beyond its top right corner
/// (`radial-gradient(64% 240% at 100% -30%, …)`).
private struct RoadmapBannerGround: View {
    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width), h = max(1, g.size.height)
            let light = Tokens.bannerLight.color
            ZStack {
                LinearGradient(colors: [Tokens.bannerTop.color, Tokens.bannerBottom.color], startPoint: .top, endPoint: .bottom)
                RadialGradient(stops: [.init(color: light, location: 0), .init(color: light.opacity(0.46), location: 0.26),
                                       .init(color: light.opacity(0), location: 0.66)],
                               center: UnitPoint(x: 1, y: -0.3), startRadius: 0, endRadius: 0.64 * w)
                    .scaleEffect(x: 1, y: 2.4 * h / (0.64 * w), anchor: UnitPoint(x: 1, y: -0.3))
            }
        }
    }
}

/// The box that ticks the next step off: a ring; pressed, it fills and shows its check.
private struct RoadmapTickStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let on = configuration.isPressed
        configuration.label
            .overlay {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(on ? Tokens.bannerInk.color : .clear)
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Tokens.bannerRing.color, lineWidth: on ? 0 : 1.75)
                    RoadmapGlyph.tick
                        .stroke(Tokens.bannerBottom.color, style: StrokeStyle(lineWidth: 1.9, lineCap: .round, lineJoin: .round))
                        .frame(width: 16, height: 16)
                        .opacity(on ? 1 : 0)
                }
                .frame(width: 24, height: 24)
                .scaleEffect(on ? 0.92 : 1)
                .animation(.easeOut(duration: Tokens.Motion.fast), value: on)
            }
            .contentShape(Rectangle())
    }
}

/// How today goes, under the next step (`.rm-pill`): a ring of today's done, "2 of 6 today", and the nearest goal with
/// a date: "Portfolio site in 83 days".
struct RoadmapPill: View {
    let today: RoadmapToday
    let wide: Bool
    @RoadmapTextScale private var scale: CGFloat

    var body: some View {
        HStack(spacing: 0) {
            RoadmapRing(fraction: today.all > 0 ? Double(today.done) / Double(today.all) : 0)
            Group {
                if today.all > 0 {
                    Text("\(Text("\(today.done) of \(today.all)").fontWeight(.semibold).foregroundStyle(.ink).monospacedDigit()) today")
                } else {
                    Text("Nothing planned today")
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.leading, 8)
            if let goal = today.goal {
                RoadmapDot().padding(.horizontal, 8)
                HStack(spacing: 0) {
                    RoadmapCap(max: wide ? 180 : 120) { Text(goal).lineLimit(1) }
                    Text(" in \(Text(Dates.plural(today.days, "day")).fontWeight(.semibold).foregroundStyle(.ink).monospacedDigit())")
                        .lineLimit(1)
                        .fixedSize()
                }
                .layoutPriority(-1)
            }
        }
        .font(.system(size: (wide ? 13 : 12.5) * scale))
        .foregroundStyle(.ink2)
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .frame(minHeight: wide ? 34 : 32)
        .background(Tokens.mapCard.color, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(Tokens.mapLine.color, lineWidth: 1) }
        .elevation(Tokens.Shadow.mapSmall, cornerRadius: 17)
        .accessibilityElement(children: .combine)
    }
}

/// Today's ring: a track, and as much of it in ink as is done.
private struct RoadmapRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle().stroke(.line2, lineWidth: 2)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(Motion.out(0.5), value: fraction)
        }
        .frame(width: 12, height: 12)
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }
}

/// A quiet dot between words (`.rm-b2 i`).
struct RoadmapDot: View {
    var body: some View {
        Circle().fill(.foreground).frame(width: 3, height: 3).opacity(0.55).accessibilityHidden(true)
    }
}

/// Words with quiet dots between them; only the last gives way, with an ellipsis.
struct RoadmapDotted: View {
    let parts: [String]
    var gap: CGFloat = 7

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(parts.enumerated()), id: \.offset) { i, part in
                if i > 0 { RoadmapDot().padding(.horizontal, gap) }
                Text(part)
                    .lineLimit(1)
                    .fixedSize(horizontal: i < parts.count - 1, vertical: false)
            }
        }
    }
}

/// As wide as what it holds, but no wider than `max` (CSS `max-width` on a word that gives way).
struct RoadmapCap: Layout {
    let max: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        return first.sizeThatFits(ProposedViewSize(width: Swift.min(proposal.width ?? max, max), height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}

/// The map's small drawings, from the web's paths: the arrow up the road, the banner's check and the panel's check.
struct RoadmapGlyph: Shape {
    /// Lines through points, in a box of `box` points.
    let lines: [[CGPoint]]
    let box: CGFloat

    static let up = RoadmapGlyph(lines: [[CGPoint(x: 6, y: 11), CGPoint(x: 12, y: 5), CGPoint(x: 18, y: 11)],
                                         [CGPoint(x: 12, y: 19), CGPoint(x: 12, y: 5.5)]], box: 24)
    static let tick = RoadmapGlyph(lines: [[CGPoint(x: 3.6, y: 8.4), CGPoint(x: 6.6, y: 11.3), CGPoint(x: 12.4, y: 4.9)]], box: 16)
    static let small = RoadmapGlyph(lines: [[CGPoint(x: 2.2, y: 5.3), CGPoint(x: 4.2, y: 7.2), CGPoint(x: 7.9, y: 3.2)]], box: 10)

    func path(in rect: CGRect) -> Path {
        let k = min(rect.width, rect.height) / box
        var p = Path()
        for line in lines {
            p.addLines(line.map { CGPoint(x: rect.minX + $0.x * k, y: rect.minY + $0.y * k) })
        }
        return p
    }
}
