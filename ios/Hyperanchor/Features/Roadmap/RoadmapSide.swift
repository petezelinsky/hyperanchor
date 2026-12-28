import SwiftUI

/// How wide the Roadmap's panel is beside the map (iPad), as on the web: by itself, and as far as it can be pulled.
enum RoadmapWidth {
    static func usual(in area: CGFloat) -> CGFloat { area >= 1000 ? 380 : 328 }

    static func fit(_ width: CGFloat?, in area: CGFloat) -> CGFloat {
        let most = min(max(area - 420, 300), 680).rounded()
        return min(max((width ?? usual(in: area)).rounded(), 300), most)
    }
}

extension View {
    /// iPad: the panel at the map's right side, behind a line that is pulled to make it wider or narrower. The map under it
    /// makes room by itself (`RoadmapMap.fit`).
    func roadmapSide(_ map: RoadmapMap, on: Bool, area: CGFloat, drag: Binding<CGFloat>, act: RoadmapActions, onEdit: @escaping (Goal) -> Void) -> some View {
        modifier(RoadmapSide(map: map, on: on, area: area, drag: drag, act: act, onEdit: onEdit))
    }
}

private struct RoadmapSide: ViewModifier {
    let map: RoadmapMap
    let on: Bool
    let area: CGFloat
    /// How far its edge has been pulled while a finger holds it (the map goes along).
    @Binding var drag: CGFloat
    let act: RoadmapActions
    let onEdit: (Goal) -> Void

    @Environment(Preferences.self) private var prefs
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var held = false

    func body(content: Content) -> some View {
        let kept = RoadmapWidth.fit(prefs.roadmapWidth, in: area)
        content.overlay(alignment: .trailing) {
            if on, map.open != nil {
                RoadmapPanel(map: map, act: act, tall: true, surface: .surface, foot: 14, onEdit: onEdit)
                    .frame(width: RoadmapWidth.fit(kept - drag, in: area))
                    .background(.surface)
                    .overlay(alignment: .leading) { edge(kept) }
                    .accessibilityElement(children: .contain)
                    .accessibilityAction(.escape) { map.close() }
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: 28)))
            }
        }
        .animation(Motion.choose(Motion.out(0.36), reduceMotion: reduceMotion), value: map.open != nil)
        .onChange(of: held) { _, held in if !held, drag != 0 { drag = 0 } }
    }

    private func edge(_ kept: CGFloat) -> some View {
        SidebarEdge(held: held)
            .gesture(
                // (Measured in the window: the edge itself moves with the finger.)
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($held) { _, held, _ in held = true }
                    .onChanged { drag = $0.translation.width }
                    .onEnded { value in
                        prefs.roadmapWidth = RoadmapWidth.fit(kept - value.translation.width, in: area)
                        drag = 0
                    }
            )
            // (Beside the drag: a finger moves a little as it taps.)
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                withAnimation(Motion.choose(Motion.out(0.36), reduceMotion: reduceMotion)) { prefs.roadmapWidth = nil }
            })
            .accessibilityElement()
            .accessibilityLabel(tr("Panel width"))
            .accessibilityValue(Stats.num(Int(kept)))
            .accessibilityAdjustableAction { way in prefs.roadmapWidth = RoadmapWidth.fit(kept + (way == .increment ? 24 : -24), in: area) }
            .accessibilityIdentifier("roadmap.edge")
    }
}
