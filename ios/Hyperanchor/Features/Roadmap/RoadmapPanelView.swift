import SwiftUI

/// What is open, beside the map (Panel.tsx): a goal, a goal reached or a week behind you. On iPad it stands at the right
/// of the map behind a hairline, like the sidebar; on iPhone it is a sheet from below, and the map stays over it.
struct RoadmapPanelView: View {
    let panel: RoadmapPanel
    /// iPhone's sheet rather than iPad's panel.
    let sheet: Bool
    /// The row to show (a step or an obstacle tapped on the map).
    let row: String?
    /// What Claude is doing for the goal's open stretch; whether it can be asked at all.
    let plan: RoadmapPlan?
    let ai: Bool
    let prevOff: Bool
    let nextOff: Bool
    var onPrev: () -> Void = {}
    var onNext: () -> Void = {}
    let onClose: () -> Void
    let onPlan: () -> Void
    let onTake: () -> Void
    let onSkip: () -> Void
    let onFix: (RoadmapWorld.Hurdle) -> Void
    let onRemove: (Obstacle) -> Void
    @Environment(\.narrowWindow) private var narrow
    @TextScale(relativeTo: .body) private var scale: CGFloat
    /// How tall the list is on screen.
    @State private var room: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            head
            Rectangle().fill(.line).frame(height: 1)
            ScrollViewReader { reader in
                ScrollView {
                    list
                        .padding(.horizontal, 12)
                        .padding(.bottom, 16)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
                .onChange(of: room) { was, _ in if was == 0 { show(row, reader) } }
                .onChange(of: row) { _, r in show(r, reader) }
            }
        }
        .background(.surface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(panel.title)
        .accessibilityIdentifier("roadmap.panel")
    }

    /// The row it was opened for comes into sight when it is further down, a little below the top (clear of the head
    /// that stays there).
    private func show(_ row: String?, _ reader: ScrollViewProxy) {
        guard let row, let at = panel.rows.firstIndex(where: { $0.id == row }) else { return }
        // About where it stands: the open stretch, then a head or a row of about 44 points each.
        let top = (panel.gap != nil ? 110.0 : 0) + Double(at + 1) * 44
        guard room > 0, top + 44 > room else { return }
        reader.scrollTo(row, anchor: UnitPoint(x: 0.5, y: sheet ? 0.25 : 0.2))
    }

    // MARK: The head

    private var head: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(panel.over)
                    .font(.system(size: 12.5 * scale))
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if sheet {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.ink2)
                            .frame(width: 30, height: 30)
                            .background(Tokens.mapButton.color, in: Circle())
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    .padding(.trailing, -13)
                    .padding(.vertical, -7)
                } else {
                    HStack(spacing: 2) {
                        icon("chevron.left", label: panel.prev, off: prevOff, action: onPrev)
                        icon("chevron.right", label: panel.next, off: nextOff, action: onNext)
                        icon("xmark", label: "Close", off: false, action: onClose)
                            .keyboardShortcut(.cancelAction)
                    }
                    .padding(.trailing, -8)
                }
            }
            .frame(minHeight: 30)
            Text(panel.title)
                .font(.system(size: 21 * scale, weight: .semibold))
                .tracking(-0.02 * 21)
                .foregroundStyle(.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, sheet ? 2 : 6)
                .accessibilityAddTraits(.isHeader)
            if !panel.sum.isEmpty {
                Text(panel.sum)
                    .font(.system(size: 13 * scale))
                    .foregroundStyle(.ink2)
                    .padding(.top, 3)
            }
            if let fore = panel.fore {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Forecast").foregroundStyle(.ink3)
                    Text(fore.t)
                        .fontWeight(fore.late ? .semibold : .medium)
                        .foregroundStyle(fore.late ? .ink : .ink2)
                }
                .font(.system(size: 13 * scale))
                .padding(.top, 2)
            }
            if !panel.why.isEmpty {
                Text(panel.why)
                    .font(.system(size: 13 * scale))
                    .foregroundStyle(.ink3)
                    .lineLimit(sheet ? 1 : 3)
                    .padding(.top, sheet ? 6 : 8)
            }
            if let strip = panel.strip { RoadmapStrip(strip: strip, room: sheet ? 30 : 36, height: sheet ? 34 : 40) }
        }
        .padding(EdgeInsets(top: sheet ? 4 : 14, leading: 20, bottom: sheet ? 14 : 16, trailing: 20))
    }

    private func icon(_ symbol: String, label: String, off: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(RoadmapIconStyle())
        .disabled(off)
        .help(label)
        .accessibilityLabel(label)
    }

    // MARK: The list

    /// The rows under their heads (a head stays at the top while its rows go by).
    private struct Part: Identifiable {
        var head: RoadmapPanel.Row?
        var rows: [RoadmapPanel.Row]
        var id: String { head?.id ?? "top" }
    }

    private var parts: [Part] {
        var out: [Part] = [Part(head: nil, rows: [])]
        for r in panel.rows {
            if case .head = r { out.append(Part(head: r, rows: [])) } else { out[out.count - 1].rows.append(r) }
        }
        return out
    }

    private var list: some View {
        let gap = panel.gap
        let offer = plan?.ideas != nil && !(gap?.ideas.isEmpty ?? true) ? gap?.ideas : nil
        return LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            if let gap { gapRow(gap, offering: offer != nil) }
            if let offer {
                ForEach(offer, id: \.key) { taskRow($0, idea: true) }
                HStack(spacing: 8) {
                    RoadmapPlanButton(title: RoadmapWords.count(offer.count, "Add {n} step", "Add {n} steps"), action: onTake)
                    RoadmapPlanButton(title: "Not now", ghost: true, action: onSkip)
                }
                .padding(EdgeInsets(top: 8, leading: 34, bottom: 6, trailing: 8))
            }
            ForEach(parts) { part in
                Section {
                    ForEach(part.rows) { r in
                        switch r {
                        case .task(let item): taskRow(item, idea: false)
                        case .obstacle(let key, let h, let when, let fix): obstacleRow(key, h, when, fix)
                        case .more(_, let t):
                            Text(t)
                                .font(.system(size: 12.5 * scale))
                                .foregroundStyle(.ink3)
                                .padding(EdgeInsets(top: 6, leading: 34, bottom: 0, trailing: 8))
                        case .head: EmptyView()
                        }
                    }
                } header: {
                    if case .head(_, let t, let n)? = part.head {
                        HStack(spacing: 12) {
                            Text(t).fontWeight(.semibold).foregroundStyle(.ink)
                            Spacer(minLength: 0)
                            Text(n).monospacedDigit().foregroundStyle(.ink3)
                        }
                        .font(.system(size: 12.5 * scale))
                        .padding(EdgeInsets(top: 14, leading: 8, bottom: 8, trailing: 8))
                        .background(.surface)
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(.isHeader)
                    }
                }
            }
            if !panel.empty.isEmpty {
                Text(panel.empty)
                    .font(.system(size: 13 * scale))
                    .foregroundStyle(.ink3)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
                    .padding(.horizontal, 8)
            }
        }
    }

    private func taskRow(_ r: RoadmapPanel.Item, idea: Bool) -> some View {
        HStack(spacing: 4) {
            Group {
                if r.done {
                    Circle().fill(.ink)
                        .frame(width: 16, height: 16)
                        .overlay { Image(systemName: "checkmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.surface) }
                } else if idea {
                    Circle().strokeBorder(.ink2, style: StrokeStyle(lineWidth: 1.5, dash: [2.4, 2]))
                        .frame(width: 14, height: 14)
                } else {
                    Circle().strokeBorder(.ink3, lineWidth: 1.5)
                        .frame(width: 14, height: 14)
                }
            }
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(r.t)
                    .font(.system(size: 13.5 * scale))
                    .foregroundStyle(r.done ? .ink2 : .ink)
                if !r.meta.isEmpty {
                    Text(r.meta)
                        .font(.system(size: 12 * scale))
                        .foregroundStyle(.ink3)
                }
            }
            .lineLimit(1)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            RoadmapSizeTag(size: r.size, done: r.done)
                .padding(.leading, 12)
        }
        .padding(.trailing, 8)
        .frame(minHeight: 36)
        .background(row == r.key ? Color.surface3 : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .id(r.key)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(idea ? "Suggested" : r.done ? "Done" : "Planned"): \(r.t)")
    }

    private func obstacleRow(_ key: String, _ h: RoadmapWorld.Hurdle, _ when: String, _ fix: String) -> some View {
        let planned = h.fix != nil
        return HStack(alignment: .top, spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5)
                .strokeBorder(planned ? .ink4 : .ink, lineWidth: 1.5)
                .frame(width: 9, height: 9)
                .rotationEffect(.degrees(45))
                .frame(width: 30, height: 20)
                .accessibilityLabel("In the way")
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(h.o.title)
                        .font(.system(size: 13.5 * scale))
                        .foregroundStyle(.ink)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(when)
                        .font(.system(size: 12 * scale))
                        .monospacedDigit()
                        .foregroundStyle(.ink3)
                }
                if !h.o.why.isEmpty {
                    Text(h.o.why)
                        .font(.system(size: 12.5 * scale))
                        .foregroundStyle(.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                if planned || !h.o.step.isEmpty {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(planned ? "Planned" : "Claude suggests").fontWeight(.medium).foregroundStyle(.ink)
                            Text(planned ? fix : h.o.step).foregroundStyle(.ink2)
                        }
                        .font(.system(size: 12.5 * scale))
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if !planned {
                            RoadmapPlanButton(title: "Add step", ghost: true) { onFix(h) }
                        }
                    }
                    .padding(EdgeInsets(top: 8, leading: 10, bottom: 8, trailing: 8))
                    .background(planned ? Color.clear : .surface2, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.line, lineWidth: 1))
                    .padding(.top, 8)
                }
                if !planned {
                    Button("Not an obstacle") { onRemove(h.o) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12.5 * scale))
                        .foregroundStyle(.ink3)
                        .frame(minHeight: narrow ? 36 : 24)
                        .contentShape(Rectangle())
                        .padding(.top, narrow ? 0 : 6)
                }
            }
        }
        .padding(EdgeInsets(top: 8, leading: 0, bottom: 6, trailing: 8))
        .background(row == key ? Color.surface3 : .clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .id(key)
        .accessibilityElement(children: .contain)
    }

    private func gapRow(_ gap: RoadmapPanel.Gap, offering: Bool) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Path { p in
                p.move(to: CGPoint(x: 2, y: 3))
                p.addLine(to: CGPoint(x: 16, y: 3))
            }
            .stroke(.ink2, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [0.01, 4.6]))
            .frame(width: 18, height: 6)
            .frame(width: 30, height: 20)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(gap.t)
                    .font(.system(size: 13.5 * scale))
                    .foregroundStyle(.ink)
                Text(gap.sub)
                    .font(.system(size: 12.5 * scale))
                    .foregroundStyle(.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 1)
                if case .think? = plan {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkle").font(.system(size: 12))
                        Text("Looking at your weeks…")
                    }
                    .font(.system(size: 13 * scale))
                    .foregroundStyle(.ink2)
                    .frame(height: 34)
                    .padding(.top, 10)
                    .accessibilityElement(children: .combine)
                } else if ai && !offering {
                    RoadmapPlanButton(title: plan.map { if case .error = $0 { "Try again" } else { "Plan next steps" } } ?? "Plan next steps",
                                      symbol: "sparkle", action: onPlan)
                        .padding(.top, 10)
                        .accessibilityIdentifier("roadmap.plan")
                }
            }
        }
        .padding(EdgeInsets(top: 16, leading: 0, bottom: 6, trailing: 8))
    }
}

/// The panel's buttons: ink with the page's words (Plan next steps, Add 3 steps), or outlined (Not now, Add step).
struct RoadmapPlanButton: View {
    let title: String
    var symbol: String?
    var ghost = false
    let action: () -> Void
    @Environment(\.narrowWindow) private var narrow
    @TextScale(relativeTo: .footnote) private var scale: CGFloat

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let symbol { Image(systemName: symbol).font(.system(size: 12, weight: .semibold)) }
                Text(title).lineLimit(1)
            }
            .font(.system(size: 13 * scale, weight: .semibold))
            .foregroundStyle(ghost ? Color.ink : .surface)
            .padding(.horizontal, 14)
            .frame(minHeight: narrow ? 40 : 34)
            .background(ghost ? Color.surface : .ink, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay {
                if ghost { RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(.line2, lineWidth: 1) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .fixedSize()
    }

    private struct PressStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.scaleEffect(configuration.isPressed ? 0.97 : 1)
        }
    }
}

/// The panel's arrows and its close: quiet, a gray square under the pointer, faint when there's nowhere to go.
private struct RoadmapIconStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled && (hovered || configuration.isPressed) ? Color.ink : .ink2)
            .background((hovered || configuration.isPressed) && enabled ? Color.surface3 : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .opacity(enabled ? 1 : 0.3)
            .onHover { hovered = $0 }
    }
}

/// The goal week by week (the web's `Strip`): done in ink, planned in gray, the open stretch as dots, this week marked;
/// under it, where it starts, what it holds and where it ends.
struct RoadmapStrip: View {
    let strip: RoadmapPanel.Strip
    let room: Double
    let height: Double
    @TextScale(relativeTo: .caption) private var scale: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(strip.bars, id: \.a) { b in bar(b) }
            }
            .frame(height: height - 1)
            .padding(.bottom, 1)
            .overlay(alignment: .bottom) { Rectangle().fill(.line).frame(height: 1) }
            .padding(.top, 18)
            HStack(alignment: .top, spacing: 12) {
                Text(strip.from)
                Spacer(minLength: 0)
                Text(strip.mid).multilineTextAlignment(.center)
                Spacer(minLength: 0)
                Text(strip.to)
            }
            .font(.system(size: 12 * scale))
            .monospacedDigit()
            .foregroundStyle(.ink3)
            .padding(.top, 8)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(strip.from) – \(strip.to): \(strip.mid)")
    }

    private func bar(_ b: RoadmapPanel.Bar) -> some View {
        let hd = b.d > 0 ? 5 + Double(b.d) * 8 : 0
        let hp = b.p > 0 ? 5 + Double(b.p) * 8 : 0
        let total = hd + hp + (hd > 0 && hp > 0 ? 1 : 0)
        let k = min(1, room / (total > 0 ? total : 1))
        let d = RoadmapGeometry.jsRound(hd * k), p = RoadmapGeometry.jsRound(hp * k)
        return VStack(spacing: 1) {
            if p > 0 {
                RoundedRectangle(cornerRadius: 2).fill(Tokens.mapBar.color).frame(maxWidth: 7).frame(height: p)
            }
            if d > 0 {
                UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2).fill(.ink).frame(maxWidth: 7).frame(height: d)
            }
        }
        .overlay {
            if b.ob && (d > 0 || p > 0) {
                Rectangle().stroke(.surface, lineWidth: 1).frame(maxWidth: 7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .overlay(alignment: .bottom) {
            if b.gap { Circle().fill(.ink3).frame(width: 2, height: 2).padding(.bottom, 3) }
        }
        .overlay {
            if b.now { Rectangle().fill(.ink).opacity(0.5).frame(width: 1).padding(.top, -6).padding(.bottom, -5) }
        }
    }
}
