import SwiftUI
import UIKit

// What the cards of Analytics share: the board's own grays, the card, the glyphs, the dark card a bar or a square shows
// when pointed at, the native way of pointing at them, and the column that fits one screen.

// MARK: - The board's grays

/// The grays of the chart and of Rhythm that the board defines for itself (RdAnalytics.dc.html, `.an7`), beside the
/// tokens: what was left open, what is planned, and Rhythm's five steps from nothing done to eight or more.
enum AnalyticsInk {
    static let open = ThemeColor(light: RGBA(hex: 0xCDCDCD), dark: RGBA(hex: 0x4B4B4B)).color
    static let planned = ThemeColor(light: RGBA(hex: 0xECECEC), dark: RGBA(hex: 0x2A2A2A)).color
    static let rhythm: [Color] = [
        ThemeColor(light: RGBA(hex: 0xF0F0F0), dark: RGBA(hex: 0x232323)).color,
        ThemeColor(light: RGBA(hex: 0xDADADA), dark: RGBA(hex: 0x3E3E3E)).color,
        ThemeColor(light: RGBA(hex: 0xB3B3B3), dark: RGBA(hex: 0x6E6E6E)).color,
        ThemeColor(light: RGBA(hex: 0x787878), dark: RGBA(hex: 0xABABAB)).color,
        ThemeColor(light: RGBA(hex: 0x161616), dark: RGBA(hex: 0xF2F2F2)).color,
    ]
}

// MARK: - The card

extension View {
    /// A card of the page: white (dark: the page's own black) with a hairline edge, 18-point corners.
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
}

// MARK: - Glyphs

/// The four-pointed spark of the AI summary (16-unit drawing, 1.1 line).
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

// MARK: - The card a bar or a square shows

/// What a bar (or a square of Rhythm) holds, on a small dark card above it: its name in bold, then a line or two.
struct PointCard: View {
    let title: String
    var lines: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .type(Tokens.Typography.caption, weight: .semibold)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .type(Tokens.Typography.caption)
                    .opacity(0.78)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .fixedSize()
        .foregroundStyle(.surface)
        .padding(.horizontal, 11)
        .padding(.top, 8)
        .padding(.bottom, 9)
        .background(.ink, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 10, y: 8)
        .accessibilityHidden(true)
    }
}

/// Places a `PointCard` above a point of the view it overlays, `gap` points clear of it, its middle over the point and
/// kept within `bounds` (the card's room, in the same coordinates). It comes in with a short fade and a 4-point rise.
struct PointCardPlacement: ViewModifier {
    /// The middle of the card's bottom edge, before it's kept within bounds.
    let anchor: CGPoint
    let bounds: ClosedRange<CGFloat>
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        let half = size.width / 2
        let x = min(max(anchor.x, bounds.lowerBound + half), max(bounds.lowerBound + half, bounds.upperBound - half))
        content
            .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
            .position(x: x, y: anchor.y - size.height / 2)
            .opacity(size == .zero ? 0 : 1)
    }
}

// MARK: - Pointing

/// Touch and the iPad's pointer over a chart, the native way (UIKit's own recognizers, so a quick swipe still scrolls
/// the page): a tap points at what's under the finger, touch and hold then slide moves along (the page holds still
/// meanwhile), the pointer points at whatever it's over.
struct PointerPad: UIViewRepresentable {
    enum Event: Equatable {
        case tap(CGPoint)
        case hold(CGPoint)
        case move(CGPoint)
        case lift
        case hover(CGPoint)
        case leave
    }

    let handle: (Event) -> Void

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held(_:)))
        hold.minimumPressDuration = 0.2
        let hover = UIHoverGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.hovered(_:)))
        for recognizer in [tap, hold, hover] { view.addGestureRecognizer(recognizer) }
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.handle = handle
    }

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

    @MainActor
    final class Coordinator: NSObject {
        var handle: (Event) -> Void

        init(handle: @escaping (Event) -> Void) {
            self.handle = handle
        }

        @objc func tapped(_ r: UITapGestureRecognizer) {
            handle(.tap(r.location(in: r.view)))
        }

        @objc func held(_ r: UILongPressGestureRecognizer) {
            switch r.state {
            case .began: handle(.hold(r.location(in: r.view)))
            case .changed: handle(.move(r.location(in: r.view)))
            case .ended, .cancelled, .failed: handle(.lift)
            default: break
            }
        }

        @objc func hovered(_ r: UIHoverGestureRecognizer) {
            switch r.state {
            case .began, .changed: handle(.hover(r.location(in: r.view)))
            default: handle(.leave)
            }
        }
    }
}

/// What a chart is pointing at, from the pad's events: `index(at:)` finds the item under a point (nil: none).
/// A tap picks an item (tapping it again lets go); holding picks what's under the finger and follows it; the pointer
/// picks what it's over and lets go when it leaves.
struct Pointing: Equatable {
    private(set) var picked: Int?
    private var hovering = false

    mutating func apply(_ event: PointerPad.Event, index: (CGPoint) -> Int?) {
        switch event {
        case .tap(let p):
            // A click under the pointer keeps what the pointer shows.
            guard !hovering else { return }
            let i = index(p)
            picked = i == picked ? nil : i
        case .hold(let p), .move(let p):
            if let i = index(p) { picked = i }
        case .lift:
            break
        case .hover(let p):
            hovering = true
            picked = index(p)
        case .leave:
            hovering = false
            picked = nil
        }
    }

    mutating func clear() { picked = nil }
}

// MARK: - One screen

/// Marks the view of a `PageColumn` that takes the height the others leave (the chart).
struct FillsColumn: LayoutValueKey {
    static let defaultValue = false
}

/// The page's blocks one under the other. With a `height` (iPad), the column is that tall and the view marked
/// `FillsColumn` takes whatever height the others leave, down to its own least; when even that doesn't fit, the column
/// grows past it and the page scrolls. Without one (iPhone), every block is as tall as it needs.
struct PageColumn: Layout {
    var spacing: CGFloat
    var height: CGFloat?

    private func heights(_ width: CGFloat, _ subviews: Subviews) -> (fixed: [CGFloat?], least: CGFloat) {
        var least: CGFloat = 0
        let fixed = subviews.map { view -> CGFloat? in
            if height != nil && view[FillsColumn.self] {
                least = view.sizeThatFits(ProposedViewSize(width: width, height: 0)).height
                return nil
            }
            return view.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        }
        return (fixed, least)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 920
        let (fixed, least) = heights(width, subviews)
        let stacked = fixed.reduce(0) { $0 + ($1 ?? least) } + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: width, height: max(stacked, height ?? 0))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (fixed, least) = heights(bounds.width, subviews)
        let taken = fixed.reduce(0) { $0 + ($1 ?? 0) } + spacing * CGFloat(max(0, subviews.count - 1))
        let rest = max(least, bounds.height - taken)
        var y = bounds.minY
        for (view, h) in zip(subviews, fixed) {
            let height = h ?? rest
            view.place(at: CGPoint(x: bounds.minX, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: height))
            y += height + spacing
        }
    }
}
