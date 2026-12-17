import SwiftUI

/// Week, Month, Year (the web's zoom): in the bar on a phone, at the foot of the map on iPad. Picking the scale already
/// on brings its view back; none is on after a zoom of the person's own.
struct RoadmapZoom: View {
    var compact = false
    @Environment(Router.self) private var router

    var body: some View {
        SegmentedSwitch(label: "Zoom", options: RoadmapGeometry.Scale.allCases.map { (Optional($0), $0.label) },
                        selection: Binding(get: { router.roadmapScale }, set: { scale in
                            router.roadmapScale = scale
                            if let scale { router.roadmapRequest = .zoom(scale, UUID()) }
                        }),
                        compact: compact,
                        reselect: {
                            if let scale = router.roadmapScale { router.roadmapRequest = .zoom(scale, UUID()) }
                        })
            .accessibilityIdentifier("zoomSwitch")
    }
}

/// The next step, as a navigator says the next turn (NextStep.tsx): one flat chip in ink, black in the light and white
/// in the dark. A step of today is ticked off right there; the chip itself opens the step in its goal. On iPad the step
/// after it shows underneath while the pointer is on the chip.
struct RoadmapNextChip: View {
    let world: RoadmapWorld
    let phone: Bool
    let onTick: (TaskItem) -> Void
    let onOpen: () -> Void
    @State private var hovered = false
    @TextScale(relativeTo: .body) private var scale: CGFloat

    var body: some View {
        let W = world
        let q = W.queue.first
        let then = W.queue.dropFirst().first
        let task = q.flatMap { $0.step.n == W.NOW && !$0.step.done ? $0.step.task : nil }
        let lead = W.goals.first
        let title = q.map { $0.step.title.isEmpty ? "Untitled" : $0.step.title } ?? (lead != nil ? "No step planned yet" : "No goal ahead yet")
        let sub: [String] = if let q {
            [RoadmapWords.relDay(q.step.n, now: W.NOW), RoadmapWords.goalName(W, q.goal)]
        } else if let lead {
            [lead.goal.title]
        } else {
            ["Set a goal, and the way to it shows here"]
        }
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if let task {
                    Button { onTick(task) } label: {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.surface.opacity(0.6), lineWidth: 2)
                            .frame(width: 24, height: 24)
                            .frame(width: 48, height: 48)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(TickStyle())
                    .accessibilityLabel("Mark “\(title)” as done")
                    .accessibilityIdentifier("roadmap.tick")
                } else {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.surface.opacity(0.66))
                        .frame(width: 48, height: 48)
                        .accessibilityHidden(true)
                }
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.system(size: 16.5 * scale, weight: .semibold))
                            .tracking(-0.014 * 16.5)
                            .foregroundStyle(.surface)
                        HStack(spacing: 7) {
                            ForEach(Array(sub.enumerated()), id: \.offset) { i, s in
                                if i > 0 {
                                    Circle().fill(Color.surface.opacity(0.66 * 0.8)).frame(width: 3, height: 3)
                                }
                                Text(s).layoutPriority(i == 0 ? 1 : 0)
                            }
                        }
                        .font(.system(size: 12.5 * scale))
                        .foregroundStyle(Color.surface.opacity(0.66))
                    }
                    .lineLimit(1)
                    .padding(.leading, 4)
                    .padding(.trailing, 14)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint(q != nil || lead != nil ? "Opens its goal" : "Opens Goals")
                .accessibilityIdentifier("roadmap.next")
            }
            .padding(.leading, 8)
            .padding(.trailing, 6)
            .frame(height: 68 * min(scale, 1.3))
            if !phone && hovered, let then {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.turn.up.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.surface.opacity(0.44))
                    Text("Then").fontWeight(.semibold).foregroundStyle(.surface)
                    Text(then.step.title.isEmpty ? "Untitled" : then.step.title)
                        .foregroundStyle(Color.surface.opacity(0.88))
                        .lineLimit(1)
                    Spacer(minLength: 10)
                    Text(RoadmapWords.relDay(then.step.n, now: W.NOW)).foregroundStyle(Color.surface.opacity(0.44))
                }
                .font(.system(size: 12.5))
                .lineLimit(1)
                .padding(.leading, 23)
                .padding(.trailing, 18)
                .frame(height: 40)
                .background(Color.surface.opacity(0.07))
                .overlay(alignment: .top) { Rectangle().fill(Color.surface.opacity(0.14)).frame(height: 1) }
            }
        }
        .background(.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onHover { hovered = $0 }
    }

    /// The box fills with the page when pressed, as the web's does under a finger.
    private struct TickStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .overlay {
                    if configuration.isPressed {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(.surface)
                            .frame(width: 24, height: 24)
                            .overlay { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(.ink) }
                            .scaleEffect(0.92)
                    }
                }
        }
    }
}

/// The card beside what the pointer is on (iPad; the web's `HoverCard`): what it is, when, and what it holds.
struct RoadmapHoverCard: View {
    let words: RoadmapWords.Card

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(words.over)
                .font(.system(size: 12))
                .foregroundStyle(.ink3)
            Text(words.title)
                .font(.system(size: 15, weight: .semibold))
                .tracking(-0.15)
                .foregroundStyle(.ink)
                .padding(.top, 2)
            if let fc = words.fc {
                (Text("\(fc.when) · ") + Text(fc.fore).fontWeight(fc.late ? .semibold : .medium).foregroundColor(fc.late ? .ink : .ink2))
                    .font(.system(size: 13))
                    .foregroundStyle(.ink2)
                    .padding(.top, 3)
            }
            if !words.sum.isEmpty {
                Text(words.sum)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.ink2)
                    .padding(.top, 3)
            }
            if !words.rows.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(words.rows.enumerated()), id: \.offset) { _, r in row(r) }
                }
                .padding(.top, 8)
                .overlay(alignment: .top) { Rectangle().fill(.line).frame(height: 1) }
                .padding(.top, 9)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(EdgeInsets(top: 12, leading: 16, bottom: 13, trailing: 16))
        .frame(minWidth: 180, maxWidth: 290, alignment: .leading)
        .background(.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Tokens.mapEdge.color, lineWidth: 1))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func row(_ r: RoadmapWords.CardRow) -> some View {
        HStack(alignment: r.k == "fix" ? .top : .center, spacing: 9) {
            Group {
                switch r.k {
                case "d": Circle().fill(.ink)
                case "ob": Rectangle().strokeBorder(.ink, lineWidth: 1.4).rotationEffect(.degrees(45)).scaleEffect(0.9)
                case "fix": Circle().strokeBorder(.ink3, style: StrokeStyle(lineWidth: 1.3, dash: [1.3, 1.6]))
                default: Circle().strokeBorder(.ink, lineWidth: 1.4)
                }
            }
            .frame(width: 7, height: 7)
            .padding(.top, r.k == "fix" ? 5 : 0)
            Text(r.t)
                .foregroundStyle(r.k == "fix" ? .ink2 : .ink)
                .lineLimit(r.k == "fix" ? nil : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !r.n.isEmpty {
                Text(r.n)
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
            }
        }
        .font(.system(size: 13))
        .frame(minHeight: r.k == "fix" ? nil : 26)
        .padding(.vertical, r.k == "fix" ? 3.5 : 0)
    }
}
