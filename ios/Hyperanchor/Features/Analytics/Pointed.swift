import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// One mark of a chart: what it says when it is pointed at, the tasks done it stands for, how high it stands (a share of
/// the chart's height), and whether it opens (a month of the year does; a day only says what it held).
struct Mark: Hashable {
    let told: AnalyticsWords.Told
    let done: Int
    let top: CGFloat
    var opens = false
}

/// Pointing at a chart, the same way in every one of them (Pointed.tsx). It lies over the marks: a grid of equal cells with
/// no gaps between them, one a mark (column by column, `rows` to a column), so the nearest mark is always the one pointed
/// at. A soft band glides over it, and a small card above it says what it holds.
///
/// - A finger: a tap shows the card, a second one (on the mark, or on the card) opens the mark, or puts the card away
///   where nothing opens. Touch and hold, then slide, runs through the marks while the page holds still; along bars
///   (`scrubs`) a slide sideways does at once. A touch elsewhere puts the card away.
/// - The iPad's pointer: the card is there at once; a click opens the mark.
/// - VoiceOver: a stop at every bar, a button where it opens. A grid of days is one stop: a swipe up or down goes from day
///   to day. A chart whose `label` says it all is one `picture`.
///
/// Nothing here leads to another page: on the web a day opens in Day, in the app a mark says what it held, and only a month
/// of the year opens, on Analytics itself.
struct Pointed: View {
    let label: String
    let marks: [Mark]
    var rows = 1
    /// Where VoiceOver begins in a grid.
    var start = 0
    var reach = Reach()
    var scrubs = false
    var picture = false
    var onOpen: (Int) -> Void = { _ in }

    /// How far the band and the taps reach over the marks and under them (the numbers on the bars, the names below them),
    /// how far above them the card may stand, how much of its cell the band leaves free on each side, and its corners.
    struct Reach {
        var over: CGFloat = 0
        var under: CGFloat = 0
        var room: CGFloat = 0
        var slim: CGFloat = 0
        var radius: CGFloat = 10
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pointing = Pointing()
    /// Where the card is: a touch on it isn't one elsewhere.
    @State private var card: CGRect = .zero
    private nonisolated static let space = "pointed"

    var body: some View {
        GeometryReader { geo in
            let columns = max(1, (marks.count + rows - 1) / rows)
            let cell = CGSize(width: max(1, geo.size.width / CGFloat(columns)),
                              height: max(1, (geo.size.height + reach.over + reach.under) / CGFloat(rows)))
            // (The period changed under a pointer at rest: there may be no such mark any more.)
            let mark = marks.indices.contains(pointing.mark) ? marks[pointing.mark] : nil
            let column = CGFloat(min(pointing.mark / rows, columns - 1))
            let row = CGFloat(pointing.mark % rows)
            // They come and go softly, each in its place; from mark to mark they glide.
            let (soft, shown) = (Motion.out(Tokens.Motion.fast), pointing.by != nil && mark != nil)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: reach.radius, style: .continuous)
                    .fill(.ink.opacity(0.055))
                    .frame(width: cell.width * (1 - 2 * reach.slim), height: cell.height)
                    .offset(x: (column + reach.slim) * cell.width, y: row * cell.height - reach.over)
                    .animation(soft) { $0.opacity(shown ? 1 : 0) }
                PointerPad(scrubs: scrubs) { event in hear(event, cell: cell, columns: columns) }
                    .frame(width: geo.size.width, height: geo.size.height + reach.over + reach.under)
                    .modifier(KeepsTheSwipe(on: scrubs))
                    .offset(y: -reach.over)
                if let mark {
                    said(mark, x: (column + 0.5) * cell.width, in: geo.size)
                        .animation(soft) { $0.opacity(shown ? 1 : 0) }
                }
            }
            .animation(pointing.glides && !reduceMotion ? soft : nil, value: pointing.mark)
            .coordinateSpace(.named(Self.space))
        }
        .accessibilityHidden(true)
        .overlay { spoken }
        // (Its types are written out: without them this one line takes the compiler seconds, if not too long.)
        .sensoryFeedback(.selection, trigger: pointing) { (old: Pointing, new: Pointing) in
            new.by == .finger && (old.by == nil || old.mark != new.mark)
        }
    }

    /// The card, over its mark and inside the chart.
    private func said(_ mark: Mark, x: CGFloat, in size: CGSize) -> some View {
        let opens = pointing.by == .finger && mark.opens
        return SaidCard(told: mark.told, opens: opens)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { card = $0 }
            .onTapGesture { open(pointing.mark) }
            .allowsHitTesting(opens)
            .alignmentGuide(.leading) { d in -max(-12, min(x - d.width / 2, size.width - d.width + 12)) }
            .alignmentGuide(.bottom) { d in d.height + min(mark.top * size.height + reach.over + 4, size.height + reach.room - d.height) }
            .frame(width: size.width, height: size.height, alignment: .bottomLeading)
    }

    private func hear(_ event: PointerPad.Event, cell: CGSize, columns: Int) {
        // (A finger that slides off the chart still points at the nearest mark.)
        func mark(at p: CGPoint) -> Int {
            let column = min(max(Int(p.x / cell.width), 0), columns - 1)
            let row = min(max(Int(p.y / cell.height), 0), rows - 1)
            return min(column * rows + row, marks.count - 1)
        }
        guard !marks.isEmpty else { return }
        switch event {
        case .tap(let p):
            let i = mark(at: p)
            if pointing.tap(i, opens: marks[i].opens) { open(i) }
        case .hold(let p): pointing.point(at: mark(at: p), by: .finger)
        case .hover(let p): pointing.point(at: mark(at: p), by: .pointer)
        case .lift: break
        case .leave: if pointing.by == .pointer { pointing.leave() }
        case .away(let p):
            if pointing.by == .finger, !card.contains(CGPoint(x: p.x, y: p.y - reach.over)) { pointing.leave() }
        }
    }

    private func open(_ i: Int) {
        pointing.leave()
        onOpen(i)
    }

    // MARK: VoiceOver

    /// Where VoiceOver is in a grid.
    @State private var stop: Int?

    @ViewBuilder
    private var spoken: some View {
        let graph = AudioGraph(title: label, marks: marks)
        if picture {
            whole(graph)
        } else if rows == 1 {
            HStack(spacing: 0) {
                ForEach(Array(marks.enumerated()), id: \.offset) { i, mark in
                    let bar = Color.clear
                        .accessibilityElement()
                        .accessibilityLabel(mark.told.spoken)
                    if mark.opens {
                        bar.accessibilityAddTraits(.isButton).accessibilityAction { onOpen(i) }
                    } else {
                        bar
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
            .accessibilityChartDescriptor(graph)
        } else {
            let i = min(stop ?? start, marks.count - 1)
            whole(graph)
                .accessibilityValue(marks.indices.contains(i) ? marks[i].told.spoken : "")
                .accessibilityAdjustableAction { way in
                    stop = max(0, min(i + (way == .increment ? 1 : -1), marks.count - 1))
                }
        }
    }

    private func whole(_ graph: AudioGraph) -> some View {
        Color.clear
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityChartDescriptor(graph)
    }
}

/// Where a slide runs along the marks, a swipe to the right doesn't pull the side panel out (iPhone).
private struct KeepsTheSwipe: ViewModifier {
    let on: Bool

    func body(content: Content) -> some View {
        if on { content.drawerSwipeYields() } else { content }
    }
}

/// What a mark says: a small card over it (`.an-said`). Under a finger, an arrow on it says that it opens.
private struct SaidCard: View {
    let told: AnalyticsWords.Told
    let opens: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(told.name)
                    .fontWeight(.semibold)
                    .foregroundStyle(.ink)
                if opens {
                    Image(systemName: Icon.next)
                        .font(.icon(9))
                        .foregroundStyle(.ink3)
                }
            }
            // (By their place, not by their words: a line gone by its words would fade where it stood, outside the card that
            // has moved on.)
            ForEach(told.lines.indices, id: \.self) { Text(told.lines[$0]).transition(.identity) }
        }
        .type(Tokens.Typography.caption)
        .foregroundStyle(.ink2)
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        // (Its words change at once as it glides.)
        .contentTransition(.identity)
        .padding(.horizontal, 12)
        .padding(.top, 8)
        .padding(.bottom, 9)
        .background(.elevated, in: RoundedRectangle(cornerRadius: Tokens.Radius.lg, style: .continuous))
        .elevation(Tokens.Shadow.float, cornerRadius: Tokens.Radius.lg)
    }
}

/// A chart for VoiceOver's audio graph and its table: the tasks done, mark by mark.
private struct AudioGraph: AXChartDescriptorRepresentable {
    let title: String
    let marks: [Mark]

    func makeChartDescriptor() -> AXChartDescriptor {
        let most = Double(max(1, marks.map(\.done).max() ?? 0))
        return AXChartDescriptor(
            title: title, summary: nil,
            xAxis: AXCategoricalDataAxisDescriptor(title: "", categoryOrder: marks.map(\.told.name)),
            yAxis: AXNumericDataAxisDescriptor(title: "Tasks done", range: 0...most, gridlinePositions: []) { Stats.num(Int($0)) },
            additionalAxes: [],
            series: [AXDataSeriesDescriptor(name: "Tasks done", isContinuous: false, dataPoints: marks.map {
                AXDataPoint(x: $0.told.name, y: Double($0.done), label: $0.told.lines.first)
            })]
        )
    }
}
