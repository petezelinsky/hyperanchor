import SwiftUI

/// Over the map's lower right corner, by the thumb: nearer and further off, and the way back to where you are once you are
/// out of sight. Over a goal's route (iPhone) only the way back, as a navigator has it: two fingers, or two taps, come
/// nearer and go further off there.
struct RoadmapTools: View {
    let map: RoadmapMap
    /// iPad: one over the other, as there is no thumb to reach them.
    var tall = false
    var zoom = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GlassGroup(spacing: 10) {
            VStack(alignment: .trailing, spacing: 10) {
                if map.away != 0 {
                    GlassIconButton(label: tr("Back to today")) { map.today() } glyph: {
                        RoadmapArrow()
                            .fill(.ink)
                            .stroke(.ink, style: StrokeStyle(lineWidth: 1.6, lineJoin: .round))
                            .frame(width: 17, height: 17)
                            // (It points the way you are.)
                            .rotationEffect(.degrees(map.away < 0 ? 0 : 180))
                    }
                    .accessibilityShowsLargeContentViewer { Text(tr("Back to today")) }
                    .accessibilityIdentifier("roadmap.today")
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8)))
                }
                if zoom {
                    let layout = tall ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
                    layout {
                        if tall { nearer }
                        further
                        if !tall { nearer }
                    }
                    .glassSurface(Capsule())
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(tr("Zoom"))
                }
            }
        }
        .animation(Motion.choose(Motion.out(), reduceMotion: reduceMotion), value: map.away)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private var nearer: some View { button(tr("Zoom in"), Icon.plus, "roadmap.zoomIn", on: map.nearer) { map.nudge(1) } }
    private var further: some View { button(tr("Zoom out"), "minus", "roadmap.zoomOut", on: map.further) { map.nudge(-1) } }

    private func button(_ label: String, _ symbol: String, _ id: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button {
            Haptics.select()
            act()
        } label: {
            Image(systemName: symbol)
                .font(.icon(16))
                // (Of the ink itself: the palest gray would drown in dark glass.)
                .foregroundStyle(on ? .ink : .off)
                .frame(width: 46, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .disabled(!on)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
        .accessibilityIdentifier(id)
    }
}

/// The tools stand on one line with you: over the sheet when that is up, and with its edge as it goes under a finger.
struct RoadmapRise: ViewModifier {
    let map: RoadmapMap
    @Environment(\.pageTabsRoom) private var row
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            // (With the sheet up the pages' row isn't there.)
            .padding(.bottom, map.rise + (map.open == nil ? row : 0))
            .animation(map.gripped ? nil : Motion.choose(Motion.out(0.36), reduceMotion: reduceMotion), value: map.rise)
    }
}
