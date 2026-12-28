import SwiftUI

// iPhone: the Roadmap's panel in the system's sheet; and a goal's own sheet over the Roadmap.

extension View {
    /// The panel in a sheet from below: half the screen at first, all of it with a pull. While it is half up, the map over it
    /// stays in reach: a tap on another goal opens that one, a tap where there is nothing puts the sheet away. Under a goal's
    /// route it keeps low, as a navigator's does: where the route goes and the line for a new step; a pull, or a tap on
    /// anything of the route, brings it half way up.
    func roadmapSheet(_ map: RoadmapMap, on: Bool, act: RoadmapActions, edited: Binding<RoadmapEdited?>, onEdit: @escaping (Goal) -> Void) -> some View {
        modifier(RoadmapSheet(map: map, on: on, act: act, edited: edited, onEdit: onEdit))
    }

    /// A goal's own sheet over the Roadmap: its words, its date and what it is about; or a new one's.
    func roadmapGoalSheet(_ edited: Binding<RoadmapEdited?>, inPanel: Bool, act: RoadmapActions) -> some View {
        modifier(RoadmapGoalSheet(edited: edited, inPanel: inPanel, act: act))
    }
}

private struct RoadmapSheet: ViewModifier {
    let map: RoadmapMap
    let on: Bool
    let act: RoadmapActions
    @Binding var edited: RoadmapEdited?
    let onEdit: (Goal) -> Void

    @Environment(Router.self) private var router
    /// The line for a new step, as high as it comes out at this text size (`RoadmapWriter`).
    @ScaledMetric(relativeTo: .callout) private var line: CGFloat = 50
    /// The screen's width, and the home indicator's room at its foot.
    @State private var width = 390.0
    @State private var foot = 34.0

    func body(content: Content) -> some View {
        let half = PresentationDetent.height(Self.asked(map.half, width, foot))
        // Low: the panel's bar and the line for a new step, nothing between them.
        let least = Double(RoadmapPanel.bar + 8 + line) + (Self.floats ? Self.air - foot : 8)
        let low = PresentationDetent.height(least)
        let tall = map.lift == .tall
        let shown = on && map.open != nil
        content
            // (iPad, its window made wider: what is open goes on in the panel beside the map.)
            .sheet(isPresented: Binding(get: { shown }, set: { if !$0, map.sheet, map.open != nil { map.close() } })) {
                // (Floating, the line for a new step stands as far from the sheet's foot as from its sides.)
                RoadmapPanel(map: map, act: act, tall: tall, surface: .elevated, foot: tall || !Self.floats ? 8 : Self.air - foot, onEdit: onEdit)
                    // (Kept low, in the place of the line for a new step: there is no room over it.)
                    .toastHost(bottom: map.routed && map.lift == .low ? (Self.floats ? Self.air + 3 - foot : 11) : 12)
                    .modifier(ShakeToUndo(free: edited == nil && router.goalPick == nil))
                    .roadmapGoalSheet($edited, inPanel: true, act: act)
                    .taskGoalSheet(inWindow: true)
                    .tint(.ink)
                    .presentationDetents(map.routed ? [low, half, .large] : [half, .large], selection: Binding(
                        get: { map.lift == .tall && !map.fell ? .large : map.lift == .low && map.routed ? low : half },
                        set: { map.lifted($0 == .large ? .tall : $0 == half || !map.routed ? .half : .low) }))
                    .onGeometryChange(for: Double.self) { Double($0.frame(in: .global).minY) } action: { top in
                        if !map.riding { map.tray(at: Self.screen.height - foot - top) }
                        map.edge(at: top)
                    }
                    .presentationBackgroundInteraction(.enabled(upThrough: half))
                    .presentationDragIndicator(.visible)
                    .sheetSurface(.elevated)
            }
            .onChange(of: shown, initial: true) { _, shown in router.roadmapSheet = shown }
            .onChange(of: Self.stands(least, width, foot), initial: true) { _, low in map.tray(low: low) }
            // (Asked for in `body`, the window would lay itself out in the middle of it, and the sheet wouldn't come up.)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in (width, foot) = (Self.screen.width, Self.screen.foot) }
            .onDisappear { router.roadmapSheet = false }
    }

    /// What to ask for, for the sheet to stand `high` points over the screen's foot (the home indicator's room). iOS adds
    /// that room to what it is asked for; iOS 26 then draws the whole sheet a little smaller, to float 8 points from every edge.
    private static func asked(_ high: Double, _ width: Double, _ foot: Double) -> Double {
        floats ? ((high + foot - 8) / (1 - 16 / width) - foot).rounded() : high
    }

    /// The other way round: how high over the screen's foot a sheet stands that was asked to be so high.
    private static func stands(_ asked: Double, _ width: Double, _ foot: Double) -> Double {
        floats ? ((asked + foot) * (1 - 16 / width) + 8 - foot).rounded() : asked
    }

    /// How far the line for a new step stands from the floating sheet's edges.
    private static let air: Double = TaskCard.margin

    /// Half up, it floats over the page; before iOS 26 it goes down to the screen's edge.
    private static var floats: Bool {
        if #available(iOS 26, *) { true } else { false }
    }

    private static var screen: (width: Double, height: Double, foot: Double) {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) ?? windows.first else { return (390, 844, 34) }
        return (Double(window.bounds.width), Double(window.bounds.height), Double(window.safeAreaInsets.bottom))
    }
}

/// The goal open in its own sheet over the Roadmap (nil: a new one is being written).
struct RoadmapEdited: Identifiable {
    let goal: Goal?
    /// Over the panel's sheet (iPhone): a page can show one sheet at a time, and that one is the panel.
    let inPanel: Bool
    var id: String { goal?.id ?? "new" }
}

private struct RoadmapGoalSheet: ViewModifier {
    @Binding var edited: RoadmapEdited?
    let inPanel: Bool
    let act: RoadmapActions
    @Environment(TaskStore.self) private var tasks
    @Environment(\.narrowWindow) private var narrow
    /// What was chosen in it, done once it has gone.
    @State private var then: (() -> Void)?

    func body(content: Content) -> some View {
        content.sheet(item: Binding(get: { edited?.inPanel == inPanel ? edited : nil }, set: { if $0 == nil { edited = nil } }), onDismiss: {
            let run = then
            then = nil
            run?()
        }) { it in
            GoalSheet(goal: it.goal, run: it.goal.flatMap { tasks.run(ofGoal: $0.id) }, toDone: false, road: narrow, onRoad: true, onEnd: ended)
                .modifier(GoalSheetSizing())
        }
    }

    private func ended(_ end: GoalSheet.End) {
        switch end {
        case .closed: break
        // The road to a new goal is there, and open, for its first step. (One that is ticked every day has none to write.)
        case .saved(let goal, let isNew):
            if isNew {
                then = {
                    guard tasks.run(ofGoal: goal.id) != nil else { return act.map.open(goal: goal.id) }
                    act.map.point(at: goal.id)
                    act.app.offer(.evening)
                }
            }
        // (The goal's card comes up at once, over the sheet as it goes.)
        case .reach(let goal): if !goal.reached { act.reach(goal) } else { then = { act.reach(goal) } }
        case .delete(let goal): then = { act.goals.remove(goal.id) }
        case .openTasks: then = { act.openToday() }
        case .openRoad: break
        }
        edited = nil
    }
}
