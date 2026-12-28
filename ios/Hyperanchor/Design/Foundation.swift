import SwiftUI

// The web's scales from design/tokens.json, for SwiftUI: type (with Dynamic Type), motion, radii and the hairlines.

// MARK: - Type

extension TextStyleName {
    var textStyle: Font.TextStyle {
        switch self {
        case .caption2: .caption2
        case .caption: .caption
        case .footnote: .footnote
        case .subheadline: .subheadline
        case .callout: .callout
        case .body: .body
        case .title3: .title3
        case .title: .title
        }
    }
}

extension Font {
    /// A step of the type scale: the Dynamic Type style it scales with (so text grows with the person's setting).
    static func token(_ step: TypeStep, weight: Font.Weight = .regular) -> Font {
        .system(step.style.textStyle, weight: weight)
    }
}

extension Text {
    /// A large number with its figures close together. The last one keeps its whole width: the system cuts a line at the
    /// edge of its words, and there the last figure would lose its side. (What stands beside it comes nearer by as much.)
    static func figures(_ words: String, close tracking: CGFloat) -> Text {
        // (The type has "no end" in one weight only; the sign comes as thin as the figures.)
        if words == "∞" { return Text(Image(systemName: "infinity")).font(.system(size: 54, weight: .light)) }
        var number = AttributedString(words)
        if let last = number.characters.indices.last, last > number.startIndex { number[number.startIndex..<last].tracking = tracking }
        return Text(number)
    }
}

extension View {
    /// Font and tracking of a step of the type scale (`text-body`, `text-headline`, … on the web).
    func type(_ step: TypeStep, weight: Font.Weight = .regular) -> some View {
        font(.token(step, weight: weight)).tracking(step.tracking * step.size)
    }
}

// MARK: - Motion

/// The motion tokens: durations and curves the whole app shares (motion.ts on the web).
enum Motion {
    static func curve(_ c: CubicCurve, _ duration: Double) -> Animation {
        .timingCurve(c.x1, c.y1, c.x2, c.y2, duration: duration)
    }

    /// Things arriving and settling: `ease-out`.
    static func out(_ duration: Double = Tokens.Motion.base) -> Animation { curve(Tokens.Motion.outCurve, duration) }
    /// Things leaving: `ease-in`.
    static func `in`(_ duration: Double = Tokens.Motion.fast) -> Animation { curve(Tokens.Motion.inCurve, duration) }
    /// A row travelling to its new place (a ticked task into Done).
    static var travel: Animation { .spring(duration: Tokens.Motion.move, bounce: 0.15) }
    /// Neighbours closing up or making room.
    static var settle: Animation { .snappy(duration: Tokens.Motion.base) }
    /// Menus, popovers and toasts on their way out: 110 ms.
    static var exit: Animation { curve(Tokens.Motion.inCurve, 0.11) }
    /// With Reduce Motion: a short fade instead of movement.
    static var reduced: Animation { .easeOut(duration: Tokens.Motion.reduced) }

    /// `animation`, or the short fade when the person asked for less motion.
    static func choose(_ animation: Animation, reduceMotion: Bool) -> Animation { reduceMotion ? reduced : animation }
}

// MARK: - Shapes and lines

extension View {
    /// A 1 pt hairline in the line color along one edge (the web's `border-b border-line`).
    func hairline(_ edge: VerticalEdge = .bottom, color: Color = .line) -> some View {
        overlay(alignment: edge == .bottom ? .bottom : .top) {
            Rectangle().fill(color).frame(height: 1)
        }
    }

    /// A tap target of at least 44 × 44 pt around a smaller control, looking the same (the web's `tap` utility).
    func tapTarget(_ size: CGFloat = 44) -> some View {
        frame(minWidth: size, minHeight: size).contentShape(Rectangle())
    }
}

/// The app's name as text, the web's Wordmark: "hyperanchor", semibold, tight.
struct Wordmark: View {
    var size: CGFloat = 17
    @TextScale(relativeTo: .body) private var scale: CGFloat

    var body: some View {
        Text(verbatim: "hyperanchor")
            .font(.system(size: size * scale, weight: .semibold))
            .tracking(-0.035 * size)
            .foregroundStyle(.ink)
            .lineLimit(1)
            .fixedSize()
            .accessibilityLabel("Hyperanchor")
    }
}

/// How much of the day on screen is done: a small ring and "2/7", quiet (the web's `DayCount`). Nothing for a day
/// without tasks. A ring that fills throws a little confetti.
struct DayCount: View {
    let done: Int
    let total: Int

    var body: some View {
        if total > 0 {
            HStack(spacing: 6) {
                Burst(active: done == total) {
                    ProgressRing(value: Double(done) / Double(total), size: 14, lineWidth: 1.75)
                }
                Text(verbatim: "\(num(done))/\(num(total))")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(done == total ? tr("All done") : tr("{done} of {total} done", ["done": num(done), "total": num(total)]))
        }
    }
}

/// The icons, one family with one line: about 1.5 points, the line of the words beside them, wherever a sign is and
/// however large. SF Symbols get there by weight (`Font.icon`): regular from 15 points up, medium at 12 to 14, semibold
/// below that, so a small mark doesn't fade and a large one doesn't weigh on the page. The few drawn by hand (Focus,
/// the AI's spark, the pages' signs, the sidebar, the calendar) are drawn with `Icon.line`. Plain shapes only: no
/// gears, no little pictures.
/// - in the bars' round glass buttons: `Icon.barSize` points (17: a symbol's line is 1.5 there);
/// - beside words (+, ×, …, arrows, the spark, a goal's mark): about the words' size;
/// - at the end of a row that opens a page: the chevron, 13 points, `ink3` (Settings' rows, Profile's cards);
/// - in menus: the system's own.
enum Icon {
    /// The line every sign is drawn with.
    static let stroke: CGFloat = 1.5
    /// The line of a sign drawn by hand `size` points across: 1.5, a little finer under 15 points so a small sign
    /// stays open (1.1 at least).
    static func line(_ size: CGFloat) -> CGFloat {
        min(stroke, max(1.1, size * 0.1))
    }
    /// A symbol's size in a bar's glass button.
    static let barSize: CGFloat = 17
    /// The line of the glyphs drawn by hand for the bars' glass buttons and in plain tiles and rows.
    static let barLine: CGFloat = stroke
    static let tileLine: CGFloat = stroke
    /// Every summary written: a plain clock, as Safari's History.
    static let history = "clock"
    /// One goal: a ring with its centre, as on the web (a diamond would be an obstacle's mark).
    static let goals = "smallcircle.filled.circle"
    /// The AI's spark where only the system's symbols go (a menu, the large content viewer); everywhere else it is
    /// drawn (`Spark`, `SparkMark`).
    static let ai = "sparkle"
    static let focus = "stopwatch"
    static let sidebar = "sidebar.left"
    static let back = "arrow.uturn.backward"
    static let more = "ellipsis"
    static let plus = "plus"
    static let previous = "chevron.left"
    static let next = "chevron.right"
    static let close = "xmark"

}

/// The bar of a sheet with pages in it (Settings, the summaries): the system's own, with its back button and its swipe.
@MainActor
enum SheetBar {
    /// The way back is drawn with the family's line, as the cross at the bar's other end (the system's chevron is a step
    /// bolder than its own cross).
    static func dress() {
        let chevron = UIImage(systemName: "chevron.backward",
                              withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .regular))
        UINavigationBar.appearance().backIndicatorImage = chevron
        UINavigationBar.appearance().backIndicatorTransitionMaskImage = chevron
    }
}

extension Font {
    /// An SF Symbol `size` points tall, with the family's line (about 1.5 points): regular from 15 points up, medium at
    /// 12 to 14, semibold below.
    static func icon(_ size: CGFloat) -> Font {
        .system(size: size, weight: size >= 15 ? .regular : size >= 12 ? .medium : .semibold)
    }
}
