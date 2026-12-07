import SwiftUI

/// The panel for what is open on the map (Panel.tsx): a goal (how far along it is, what comes next, what got done) or a
/// stretch of days (every task in it with what became of it, and its size). ‹ and › go to the one before or after; its
/// link opens the rest in Goals or Tasks. Tasks are only told here; they are ticked in Tasks.
struct RoadmapPanelView: View {
    let panel: RoadmapPanel
    /// iPhone's sheet (its own margins and grounds) rather than the side of the map.
    let sheet: Bool
    let canPrev: Bool
    let canNext: Bool
    let onShift: @MainActor (Int) -> Void
    let onClose: @MainActor () -> Void
    let onLink: @MainActor (RoadmapPanel.Link) -> Void
    let onBar: @MainActor (Int) -> Void

    var body: some View {
        let head = RoadmapPanelHead(panel: panel, sheet: sheet, canPrev: canPrev, canNext: canNext, onShift: onShift, onClose: onClose,
                                    onLink: onLink, onBar: onBar)
        if sheet {
            // the sheet: the same panel, its list scrolling with it
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    head
                    RoadmapPanelList(panel: panel, sheet: true)
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        } else {
            // the side of the map: the head stays, the list scrolls under it
            VStack(alignment: .leading, spacing: 0) {
                head
                ScrollView { RoadmapPanelList(panel: panel, sheet: false) }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

/// The side of the map on iPad (`.rm-dr`): a card along the right edge, 12 points in, sliding in from the right.
struct RoadmapDrawer<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: 340)
            .frame(maxHeight: .infinity)
            .background(Tokens.mapCard.color)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Tokens.mapLine.color, lineWidth: 1) }
            .elevation(Tokens.Shadow.map, cornerRadius: 22)
            .padding(12)
    }
}

private struct RoadmapPanelHead: View {
    let panel: RoadmapPanel
    let sheet: Bool
    let canPrev: Bool
    let canNext: Bool
    let onShift: @MainActor (Int) -> Void
    let onClose: @MainActor () -> Void
    let onLink: @MainActor (RoadmapPanel.Link) -> Void
    let onBar: @MainActor (Int) -> Void
    @RoadmapTextScale private var scale: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(panel.over)
                    .font(.system(size: 12.5 * scale))
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    RoadmapIconButton(symbol: Icon.previous, label: "Earlier", enabled: canPrev) { onShift(-1) }
                    RoadmapIconButton(symbol: Icon.next, label: "Later", enabled: canNext) { onShift(1) }
                    RoadmapIconButton(symbol: Icon.close, label: "Close", enabled: true, action: onClose)
                }
            }
            .frame(minHeight: 30)
            .padding(.trailing, -8)
            Text(panel.title)
                .font(.system(size: 21 * scale, weight: .semibold))
                .tracking(-0.02 * 21)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
                .accessibilityAddTraits(.isHeader)
            if !panel.sum.isEmpty {
                Text(panel.sum)
                    .font(.system(size: 13 * scale))
                    .foregroundStyle(.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 3)
            }
            if !panel.why.isEmpty {
                Text(panel.why)
                    .font(.system(size: 13 * scale))
                    .foregroundStyle(.ink3)
                    .lineLimit(4)
                    .padding(.top, 8)
            }
            if !panel.bars.isEmpty {
                RoadmapBars(bars: panel.bars, month: panel.kind == .month, onBar: onBar)
                    .padding(.top, 18)
            }
            if let meter = panel.meter {
                RoadmapMeter(meter: meter).padding(.top, 16)
            }
            if let link = panel.link {
                Button { onLink(link) } label: {
                    HStack(spacing: 5) {
                        Text(link.isGoal ? "Open in Goals" : "Open in Tasks")
                            .font(.system(size: 13 * scale, weight: .medium))
                            .foregroundStyle(.ink)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 10 * scale, weight: .semibold))
                            .foregroundStyle(.ink3)
                            .accessibilityHidden(true)
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 8)
                    .frame(minHeight: 28)
                    .contentShape(Rectangle())
                }
                .buttonStyle(RoadmapQuietStyle(radius: 8, reach: 44))
                .padding(.leading, -6)
                .padding(.top, 4)
                .padding(.bottom, -8)
            }
        }
        .padding(sheet ? EdgeInsets(top: 12, leading: 16, bottom: 14, trailing: 16) : EdgeInsets(top: 14, leading: 20, bottom: 16, trailing: 20))
    }
}

/// ‹, › and × of the panel: 30 points to the eye, 44 to the finger.
private struct RoadmapIconButton: View {
    let symbol: String
    let label: String
    let enabled: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.ink2)
                .frame(width: 30, height: 30)
        }
        .buttonStyle(RoadmapQuietStyle(radius: 9, reach: 44))
        .padding(-7)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
        .help(label)
    }
}

/// A quiet button: a soft ground while it is pressed (and the pointer's own highlight on iPad), reachable by a finger
/// across `reach` points around it.
private struct RoadmapQuietStyle: ButtonStyle {
    let radius: CGFloat
    var reach: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.surface3 : .clear, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .contentShape(.hoverEffect, RoundedRectangle(cornerRadius: radius, style: .continuous))
            .hoverEffect(.highlight)
            .frame(minWidth: reach, minHeight: reach)
            .contentShape(Rectangle())
    }
}

/// A week or a month as bars: one for a day, as tall as the day had tasks; the dark part what got done. A bar opens
/// its day.
private struct RoadmapBars: View {
    let bars: [RoadmapPanel.Bar]
    let month: Bool
    let onBar: @MainActor (Int) -> Void
    @RoadmapTextScale private var scale: CGFloat

    var body: some View {
        let h = RoadmapPanel.barHeight
        HStack(alignment: .bottom, spacing: 0) {
            ForEach(bars) { b in
                Button { onBar(b.n) } label: {
                    VStack(spacing: 0) {
                        VStack(spacing: 2) {
                            if b.open > 0 || b.empty {
                                UnevenRoundedRectangle(cornerRadii: top(b.empty ? 1 : month ? 2 : 4, bottom: b.empty ? 1 : 0), style: .circular)
                                    .fill(.line2)
                                    .frame(width: b.empty ? (month ? 4 : 10) : (month ? 6 : 22), height: b.open)
                            }
                            if b.done > 0 {
                                UnevenRoundedRectangle(cornerRadii: top(b.doneOnTop ? (month ? 2 : 4) : 0, bottom: 0), style: .circular)
                                    .fill(.ink)
                                    .frame(width: month ? 6 : 22, height: b.done)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: h, maxHeight: h, alignment: .bottom)
                        Text(b.label)
                            .font(.system(size: 11.5 * scale, weight: b.now ? .semibold : .medium))
                            .foregroundStyle(b.now ? .ink : .ink3)
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .frame(height: 17 * scale)
                            .padding(.top, 7)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(b.tip)
                .help(b.tip)
            }
        }
        .overlay(alignment: .top) {
            Rectangle().fill(Tokens.mapLine.color).frame(height: 1).offset(y: h).accessibilityHidden(true)
        }
    }

    private func top(_ r: CGFloat, bottom: CGFloat) -> RectangleCornerRadii {
        RectangleCornerRadii(topLeading: r, bottomLeading: bottom, bottomTrailing: bottom, topTrailing: r)
    }
}

/// How far along a goal (or a day) is: a thin bar, and the words under it.
private struct RoadmapMeter: View {
    let meter: RoadmapPanel.Meter
    @RoadmapTextScale private var scale: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            if let pct = meter.pct {
                Capsule()
                    .fill(.line2)
                    .frame(height: 4)
                    .overlay(alignment: .leading) {
                        GeometryReader { g in
                            Capsule().fill(.ink).frame(width: g.size.width * min(1, max(0, pct / 100)))
                        }
                    }
                    .clipShape(Capsule())
                    .accessibilityElement()
                    .accessibilityValue(Text("\(Int(pct.rounded()))%"))
            }
            if !meter.m0.isEmpty || !meter.m1.isEmpty {
                HStack(spacing: 12) {
                    Text(meter.m0)
                    Spacer(minLength: 0)
                    Text(meter.m1)
                }
                .font(.system(size: 12 * scale))
                .monospacedDigit()
                .foregroundStyle(.ink3)
            }
        }
    }
}

/// Every task of what is open, with what became of it, under the heads of its days (or "Next" and "Done").
private struct RoadmapPanelList: View {
    let panel: RoadmapPanel
    let sheet: Bool
    @RoadmapTextScale private var scale: CGFloat

    /// The rows under their heads (a day's own panel has none).
    private var groups: [(head: RoadmapPanel.Row?, tasks: [RoadmapPanel.Task])] {
        var out: [(head: RoadmapPanel.Row?, tasks: [RoadmapPanel.Task])] = []
        for row in panel.rows {
            switch row {
            case .head: out.append((row, []))
            case .task(let t):
                if out.isEmpty { out.append((nil, [])) }
                out[out.count - 1].tasks.append(t)
            }
        }
        return out
    }

    var body: some View {
        Group {
            if panel.rows.isEmpty {
                Text(panel.empty)
                    .font(.system(size: 13 * scale))
                    .foregroundStyle(.ink3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 8)
                    .padding(.top, sheet ? 24 : 32)
                    .padding(.bottom, 32)
            } else {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                    ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                        Section {
                            ForEach(group.tasks, id: \.id) { RoadmapTaskRow(task: $0) }
                        } header: {
                            if case .head(_, let title, let count, let now)? = group.head {
                                HStack(spacing: 12) {
                                    Text(title).fontWeight(.semibold).foregroundStyle(.ink)
                                    Spacer(minLength: 0)
                                    Text(count).foregroundStyle(.ink3).monospacedDigit()
                                }
                                .font(.system(size: 12.5 * scale))
                                .padding(.horizontal, 8)
                                .padding(.top, 12)
                                .padding(.bottom, 8)
                                .frame(minHeight: 38)
                                .background(sheet ? Color.elevated : Tokens.mapCard.color)
                                .accessibilityElement(children: .combine)
                                .accessibilityAddTraits(.isHeader)
                                .accessibilityAddTraits(now ? .isSelected : [])
                            }
                        }
                    }
                }
                .padding(.horizontal, sheet ? 8 : 12)
                .padding(.bottom, 14)
            }
        }
        .overlay(alignment: .top) { Rectangle().fill(sheet ? Color.line : Tokens.mapLine.color).frame(height: 1) }
    }
}

/// A task of the panel: what became of it (a disc with a check when done, an empty ring when not), its title, the goal
/// it leads to or a note, and its size.
private struct RoadmapTaskRow: View {
    let task: RoadmapPanel.Task
    @RoadmapTextScale private var scale: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            ZStack {
                if task.state == .done {
                    Circle().fill(.ink)
                    RoadmapGlyph.small
                        .stroke(.surface, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
                        .frame(width: 10, height: 10)
                } else {
                    Circle().strokeBorder(.ink4, lineWidth: 1.5)
                }
            }
            .frame(width: 16, height: 16)
            .frame(width: 30, height: 30)
            .accessibilityElement()
            .accessibilityLabel(task.state == .done ? "Done" : task.state == .left ? "Left open" : "Not done yet")
            VStack(alignment: .leading, spacing: 0) {
                Text(task.title)
                    .font(.system(size: 13.5 * scale))
                    .foregroundStyle(task.state == .todo ? .ink : .ink2)
                    .lineLimit(1)
                if !task.tag.isEmpty || !task.note.isEmpty {
                    HStack(spacing: 0) {
                        if !task.tag.isEmpty { Text(task.tag).lineLimit(1) }
                        if !task.tag.isEmpty && !task.note.isEmpty { RoadmapDot().padding(.horizontal, 6) }
                        if !task.note.isEmpty { Text(task.note).lineLimit(1).fixedSize() }
                    }
                    .font(.system(size: 12 * scale))
                    .foregroundStyle(.ink3)
                }
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            RoadmapSizeTag(size: task.size, done: task.state == .done)
                .padding(.leading, 12)
        }
        .padding(.trailing, 8)
        .frame(minHeight: 36)
        .accessibilityElement(children: .combine)
    }
}

/// The card for a stretch under the pointer (iPad): its name, and what it held.
struct RoadmapHoverCard: View {
    let words: RoadmapWords.Card
    @RoadmapTextScale private var scale: CGFloat

    var body: some View {
        RoadmapCap(max: 300) {
            VStack(alignment: .leading, spacing: 2) {
                Text(words.over)
                    .font(.system(size: 12 * scale))
                    .foregroundStyle(.ink3)
                Text(words.title)
                    .font(.system(size: 15 * scale, weight: .semibold))
                    .tracking(-0.15)
                    .foregroundStyle(.ink)
                Text(words.sum)
                    .font(.system(size: 12.5 * scale))
                    .foregroundStyle(.ink2)
            }
            .lineLimit(1)
            .padding(EdgeInsets(top: 12, leading: 16, bottom: 13, trailing: 16))
            .frame(minWidth: 168, alignment: .leading)
            .background(Tokens.mapCard.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Tokens.mapLine.color, lineWidth: 1) }
            .elevation(Tokens.Shadow.map, cornerRadius: 16)
        }
        .fixedSize()
        .allowsHitTesting(false)
        .accessibilityElement(children: .combine)
    }
}

extension RoadmapPanel.Link {
    var isGoal: Bool { if case .goal = self { true } else { false } }
}
