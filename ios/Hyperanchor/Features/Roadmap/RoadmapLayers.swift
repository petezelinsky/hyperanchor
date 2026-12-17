import SwiftUI

// The Roadmap's layers, each reading only what it shows of the controller, so a move of the map repaints the map and
// the arrow, not the panel.

/// The map: repainted as the view moves, apart from the rest of the page.
struct RoadmapMapLayer: View {
    let map: RoadmapController
    @Environment(\.colorScheme) private var scheme

    private static let light = RoadmapInks(dark: false), dark = RoadmapInks(dark: true)

    var body: some View {
        if let scene = map.scene {
            RoadmapCanvas(scene: scene, inks: scheme == .dark ? Self.dark : Self.light)
        }
    }
}

/// You: the arrow on today's line, while today is in sight.
struct RoadmapYouLayer: View {
    let map: RoadmapController

    var body: some View {
        if let you = map.you {
            RoadmapYou().position(x: you.x, y: you.y)
        }
    }
}

/// The map for VoiceOver, Voice Control and a keyboard (the web's `.sr-only` list): one element that moves the map
/// later and earlier, a button for each goal (its name, when it is due and when it is likely done) where its name
/// shows, and what got done this week. Touches go through to the map.
struct RoadmapAccessLayer: View {
    let map: RoadmapController
    let span: String?
    let today: DayKey

    var body: some View {
        if let W = map.world, let seen = map.scene?.seen {
            let size = map.size
            ZStack(alignment: .topLeading) {
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel("Roadmap")
                    .accessibilityValue(span ?? "")
                    .accessibilityHint("Swipe up or down to move the map later or earlier.")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: map.nudge(1)
                        case .decrement: map.nudge(-1)
                        @unknown default: break
                        }
                    }
                let ahead = W.goals.map { g -> (String, String) in
                    let fc = RoadmapWords.fore(g, now: W.NOW, today: today)
                    return (g.id, "\(g.goal.title): \(fc.when) · \(fc.fore)")
                }
                let reached = W.reached.map { r in (r.id, "\(r.goal.title): Reached · \(RoadmapWords.shortDay(r.n, now: W.NOW))") }
                ForEach(ahead + reached, id: \.0) { id, label in
                    let box = seen.boxes.first { $0.g == id }?.rect
                    Color.clear
                        .frame(width: box.map { max(44, $0.width) } ?? 44, height: 44)
                        .position(x: RoadmapWorld.clamp(Double(box?.midX ?? 22), 22, max(22, size.width - 22)),
                                  y: RoadmapWorld.clamp(Double(box?.midY ?? 22), 22, max(22, size.height - 22)))
                        .accessibilityElement()
                        .accessibilityLabel(label)
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { map.open(.goal(id)) }
                }
                Color.clear
                    .frame(width: 44, height: 44)
                    .position(x: 22, y: max(22, size.height - 22))
                    .accessibilityElement()
                    .accessibilityLabel("What got done this week")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { map.open(.week(RoadmapWorld.weekOf(W.NOW))) }
            }
            .allowsHitTesting(false)
        }
    }
}

/// The card for what the pointer is on (iPad): beside it, kept inside the map top and bottom.
struct RoadmapCardLayer: View {
    let map: RoadmapController
    let today: DayKey
    @State private var height: CGFloat = 0

    var body: some View {
        if let card = map.card, let W = map.world, let words = RoadmapWords.card(W, card.mark, today: today) {
            let y = max(12, min(card.y, map.size.height - height - 16))
            RoadmapHoverCard(words: words)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .frame(width: 0, height: 0, alignment: card.right ? .topLeading : .topTrailing)
                .offset(x: card.x, y: y)
        }
    }
}

/// iPad: the panel along the map's right side, behind a hairline, sliding in (fading, with Reduce Motion).
struct RoadmapSideLayer<Panel: View>: View {
    let map: RoadmapController
    @ViewBuilder let panel: () -> Panel
    let reduceMotion: Bool

    var body: some View {
        ZStack(alignment: .trailing) {
            if map.sel != nil {
                panel()
                    .frame(width: RoadmapController.panelWidth)
                    .frame(maxHeight: .infinity)
                    .background(.surface)
                    .overlay(alignment: .leading) { Rectangle().fill(.line).frame(width: 1) }
                    .transition(reduceMotion ? .opacity : .move(edge: .trailing))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .animation(reduceMotion ? Motion.reduced : Motion.out(), value: map.sel == nil)
    }
}

/// iPhone: the panel as a sheet from below, about three fifths of the map with the map above it still in reach; pulled
/// up, all of it; pulled down, it closes.
struct RoadmapSheet<Panel: View>: View {
    let map: RoadmapController
    @ViewBuilder let panel: () -> Panel
    @State private var detent: PresentationDetent?

    var body: some View {
        let low = PresentationDetent.height(map.sheetHeight)
        panel()
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.bottom } action: { map.setSheet($0) }
            .presentationDetents([low, .large], selection: Binding(get: { detent ?? low }, set: { detent = $0 }))
            .presentationDragIndicator(.visible)
            .presentationBackgroundInteraction(.enabled(upThrough: low))
            .presentationBackground(.surface)
            .presentationCornerRadius(26)
    }
}
