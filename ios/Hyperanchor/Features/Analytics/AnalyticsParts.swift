import SwiftUI

// What the blocks of Analytics share: the page's measures and its column, the card, the glyphs, and the soft band of light
// over what is still on its way.

// MARK: - How the page lies

/// The page's measures (analytics.css). Its blocks fold by the width of the area it has, not by the device: a narrow
/// window, or a sidebar on either side, folds it the same way. On iPad the page is as tall as that area, and a low one
/// takes the air out first, a little at a time.
struct Measures: Equatable {
    /// The area's width.
    var width: CGFloat = 1024
    /// How much air it has: 1, all it likes; 0, as little as it takes.
    var air: CGFloat = 1

    /// A phone's measures: closer to the edges, shorter names, the four numbers two by two.
    var phone: Bool { width < 580 }
    /// Effort and Rhythm one under the other.
    var stacked: Bool { width < 640 }
    /// Room for the four numbers beside the result, and whether they are a little smaller there.
    var beside: Bool { width >= 808 }
    var snug: Bool { beside && width < 920 }

    /// Around the page, and between its blocks.
    var top: CGFloat { phone ? 4 : 12 + 8 * air }
    var bottom: CGFloat { phone ? 28 : 14 + 10 * air }
    var margin: CGFloat { phone ? 12 : 24 }
    var gap: CGFloat { phone ? 12 : 10 + 4 * air }
    /// Inside a card.
    var head: CGFloat { phone ? 16 : 13 + 5 * air }
    var side: CGFloat { phone ? 18 : 24 }
    var foot: CGFloat { phone ? 14 : 11 + 5 * air }
}

extension EnvironmentValues {
    @Entry var measures = Measures()
}

/// The page's four blocks: the result; under it the chart; under that Effort and Rhythm, side by side (`stacked`: one
/// under the other). The chart and the row under it are equally tall: with a `height` for the page they share what the
/// result leaves of it, without one they have a height of their own and the page scrolls.
struct PageColumn: Layout {
    let gap: CGFloat
    let stacked: Bool
    let height: CGFloat?
    /// How much larger than usual the text is: the blocks grow with it.
    let scale: CGFloat

    private func frames(_ width: CGFloat, _ blocks: Subviews) -> [CGRect] {
        let result = blocks[0].sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        let share = height.map { max(204 * scale, min(($0 - result - 2 * gap) / 2, 460)) }
        let (chart, card) = (share ?? 300 * scale, share ?? 270 * scale)
        let under = result + gap + chart + gap
        let half = stacked ? width : (width - gap) / 2
        return [
            CGRect(x: 0, y: 0, width: width, height: result),
            CGRect(x: 0, y: result + gap, width: width, height: chart),
            CGRect(x: 0, y: under, width: half, height: card),
            CGRect(x: stacked ? 0 : half + gap, y: stacked ? under + card + gap : under, width: half, height: card),
        ]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 920
        return CGSize(width: width, height: frames(width, subviews)[3].maxY)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (block, frame) in zip(subviews, frames(bounds.width, subviews)) {
            block.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}

// MARK: - The card

extension View {
    /// A card's surface: white (dark: the page's own black) with a hairline edge, 18-point corners.
    func analyticsCard() -> some View {
        background(.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.line, lineWidth: 1))
    }

    /// A card's title ("Done per day", "Effort", "Rhythm").
    func analyticsTitle() -> some View {
        type(Tokens.Typography.callout, weight: .semibold)
            .foregroundStyle(.ink)
            .accessibilityAddTraits(.isHeader)
    }

    /// The line under it, and the period's name.
    func analyticsNote() -> some View {
        type(Tokens.Typography.footnote)
            .foregroundStyle(.ink3)
    }
}

/// One of the three charts in its card: a heading, and under it the plot, as tall as the card allows.
struct ChartCard<Heading: View, Plot: View>: View {
    @ViewBuilder let heading: Heading
    @ViewBuilder let plot: Plot
    @Environment(\.measures) private var measures

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            heading
            // (Names and numbers have only so much room here, however large the text.)
            plot.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        }
        .padding(.top, measures.head)
        .padding(.horizontal, measures.side)
        .padding(.bottom, measures.foot)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .analyticsCard()
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Glyphs

/// Claude's spark: an outline, or filled. While Claude writes it breathes (a quarter turn in and smaller, and back); under
/// the pointer it turns a quarter.
struct SparkMark: View {
    var filled = false
    var breathing = false
    var turned = false
    /// The width of its line; by default about a ninth of its size, as the words beside it.
    var line: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: !breathing || reduceMotion)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
            let breath = breathing && !reduceMotion ? (1 - cos(2 * .pi * t)) / 2 : 0
            glyph
                .rotationEffect(.degrees(90 * breath))
                .scaleEffect(1 - 0.22 * breath)
        }
        .rotationEffect(.degrees(turned && !reduceMotion ? 90 : 0))
        .scaleEffect(turned && !reduceMotion ? 1.12 : 1)
        .animation(Motion.out(Tokens.Motion.data), value: turned)
        .accessibilityHidden(true)
    }

    private var glyph: some View {
        GeometryReader { geo in
            ZStack {
                if filled { SparkGlyph().fill(.foreground) }
                SparkGlyph().stroke(.foreground, style: StrokeStyle(lineWidth: line ?? geo.size.width * 0.11, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

/// The spark's shape: four slender points (a 16-unit drawing).
struct SparkGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 16
        let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(8, 2.25))
        path.addCurve(to: p(13.75, 8), control1: p(8.3, 6.3), control2: p(9.7, 7.7))
        path.addCurve(to: p(8, 13.75), control1: p(9.7, 8.3), control2: p(8.3, 9.7))
        path.addCurve(to: p(2.25, 8), control1: p(7.7, 9.7), control2: p(6.3, 8.3))
        path.addCurve(to: p(8, 2.25), control1: p(6.3, 7.7), control2: p(7.7, 6.3))
        path.closeSubpath()
        return path
    }
}

/// The comparison's arrow (12-unit drawing): up; turned over, down.
struct TrendArrow: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 12
        let p = { (x: CGFloat, y: CGFloat) in CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        var path = Path()
        path.move(to: p(6, 10))
        path.addLine(to: p(6, 2))
        path.move(to: p(2.5, 5.5))
        path.addLine(to: p(6, 2))
        path.addLine(to: p(9.5, 5.5))
        return path
    }
}

/// The average: a dashed line across.
struct AverageLine: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
        .strokedPath(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
    }
}

// MARK: - Still on its way

/// Where something is still on its way: its shape in a soft gray, with a band of light passing over it every 1.3
/// seconds (the web's `.skeleton`); `delay` staggers it against its neighbours. Still with Reduce Motion.
struct Skeleton: View {
    var radius: CGFloat = 99
    var delay: Double = 0
    var fill: Color = .surface3
    var light: Color = .line2
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        shape
            .fill(fill)
            .overlay {
                if !reduceMotion {
                    TimelineView(.animation) { timeline in
                        GeometryReader { geo in
                            let w = geo.size.width
                            let t = ((timeline.date.timeIntervalSinceReferenceDate - delay) / 1.3).truncatingRemainder(dividingBy: 1)
                            let eased = t * t * (3 - 2 * t)
                            // `background-size: 220%`, from `background-position: 120%` to `-100%`.
                            LinearGradient(stops: [.init(color: fill, location: 0), .init(color: light, location: 0.45), .init(color: fill, location: 0.9)],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: w * 2.2)
                                .offset(x: -1.44 * w + 2.64 * w * eased)
                        }
                    }
                    .clipShape(shape)
                }
            }
            .accessibilityHidden(true)
    }
}
