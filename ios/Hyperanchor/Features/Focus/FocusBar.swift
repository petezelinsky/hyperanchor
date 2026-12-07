import SwiftUI

/// Focus's bar (FocusPanel.tsx's header): the way out on the left, where the day stands in the middle, the timer on the
/// right. The sides keep their own widths, so their words are never cut; the middle stays in the middle of the bar
/// while it has the room. How much each part says goes by the bar's width, as on the web: a dot per task (a dozen on a
/// wide bar, five on a phone's), a plain bar for longer days (a short one on a phone, none on the narrowest), or just
/// "3 of 15"; the time being up said short on a phone; no tape on the narrowest.
struct FocusBar: View {
    let done: Int
    let total: Int
    /// Nothing is left to do.
    let finished: Bool
    let clock: FocusClock
    let leave: () -> Void

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 402

    var body: some View {
        let regular = sizeClass == .regular
        let marks = FocusWhere.marks(total: total, barWidth: width)
        BarRow(spacing: 12) {
            LeaveButton(regular: regular, action: leave)
            ViewThatFits(in: .horizontal) {
                FocusWhere(done: done, total: total, finished: finished, marks: marks)
                FocusWhere(done: done, total: total, finished: finished, marks: .none)
            }
            FocusTimer(clock: clock, short: width < 420, bare: width < 350)
        }
        .padding(.horizontal, regular ? 16 : 12)
        .frame(minHeight: regular ? 56 : 52)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // The bar keeps its size from the largest text sizes on (its controls show large on a long press).
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// The bar's three parts in a row: the first at the left edge and the last at the right, each as wide as it is; the one
/// between them in the middle of the bar — or, where a side reaches that far, in the middle of the room they leave.
/// (Short of room for even the least the middle can say, the last is offered what is left.)
private struct BarRow: Layout {
    var spacing: CGFloat = 12

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        let natural = sizes.map(\.width).reduce(0, +) + spacing * CGFloat(max(0, subviews.count - 1))
        return CGSize(width: proposal.width ?? natural, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let leading = subviews[0].sizeThatFits(.unspecified)
        // The last part gives way before it would crowd out the least the middle has to say ("3 of 15"): on a narrow
        // phone at the largest text, the words that the time is up draw a little smaller.
        let fewest = subviews[1].sizeThatFits(ProposedViewSize(width: 0, height: nil)).width
        let widest = max(0, bounds.width - leading.width - fewest - 2 * spacing)
        var offer = ProposedViewSize.unspecified
        var trailing = subviews[2].sizeThatFits(offer)
        if trailing.width > widest {
            offer = ProposedViewSize(width: widest, height: nil)
            trailing = subviews[2].sizeThatFits(offer)
        }
        subviews[0].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing, proposal: offer)
        // What's between them gets the room they leave, and says as much as fits in it.
        let room = ProposedViewSize(width: max(0, bounds.width - leading.width - trailing.width - 2 * spacing), height: nil)
        let middle = subviews[1].sizeThatFits(room)
        let least = bounds.minX + leading.width + spacing
        let most = max(least, bounds.maxX - trailing.width - spacing - middle.width)
        let x = min(max(bounds.midX - middle.width / 2, least), most)
        subviews[1].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: room)
    }
}

/// "Leave focus" ("Leave" on phones), with its key on a keyboard. On iPhone it is 36 points tall, as the controls of
/// the bar on top of the other pages are (32 on iPad); its taps reach 44.
private struct LeaveButton: View {
    let regular: Bool
    let action: () -> Void
    @Environment(\.showsKeyHints) private var keyHints

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Radius.sm, style: .continuous)
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: Icon.close)
                    .font(.system(size: 12, weight: .regular))
                    .accessibilityHidden(true)
                Text(regular ? "Leave focus" : "Leave")
                    .lineLimit(1)
                if keyHints { KeyHint(key: "Esc") }
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.ink)
            .padding(.leading, 10)
            .padding(.trailing, keyHints ? 6 : 12)
            .frame(minHeight: regular ? 32 : 36)
            .background(.surface, in: shape)
            .overlay(shape.strokeBorder(.line2, lineWidth: 1))
            .tapTarget()
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel("Leave focus")
        .accessibilityShowsLargeContentViewer()
        .accessibilityIdentifier("focus.exit")
    }
}

/// Where the day stands (the web's `Where`): a dot per task (a plain bar for long days), the one in hand outlined, and
/// "3 of 7". Short of room, the words alone.
struct FocusWhere: View {
    enum Marks: Equatable {
        case dots
        case bar(width: CGFloat)
        case none
    }

    let done: Int
    let total: Int
    let finished: Bool
    var marks = Marks.dots

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The web's rule, by the bar's width: dots while they fit (a dozen on a bar 480 wide or more, five on a phone's);
    /// beyond that a plain bar, 96 wide on a wide bar, 40 on a phone's, none under 380.
    static func marks(total: Int, barWidth: CGFloat) -> Marks {
        if barWidth >= 480 { return total <= 12 ? .dots : .bar(width: 96) }
        if total <= 5 { return .dots }
        return barWidth >= 380 ? .bar(width: 40) : .none
    }

    var body: some View {
        if total > 0 {
            let at = min(done + 1, total)
            HStack(spacing: 10) {
                Group {
                    switch marks {
                    case .none:
                        EmptyView()
                    case .dots:
                        HStack(spacing: 5) {
                            ForEach(0..<total, id: \.self) { i in
                                Circle()
                                    .fill(i < done ? Color.ink : i == done ? Color.clear : Color.line2)
                                    .overlay {
                                        Circle()
                                            .strokeBorder(Color.ink, lineWidth: 1.5)
                                            .opacity(i == done ? 1 : 0)
                                    }
                                    .frame(width: 6, height: 6)
                            }
                        }
                    case .bar(let width):
                        Capsule()
                            .fill(.line2)
                            .frame(width: width, height: 4)
                            .overlay(alignment: .leading) {
                                Capsule()
                                    .fill(Color.ink)
                                    .frame(width: width * CGFloat(done) / CGFloat(total))
                            }
                    }
                }
                .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.data), value: done)
                Text(verbatim: "\(finished ? total : at) of \(total)")
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(finished ? "All \(total) done" : "Task \(at) of \(total)")
            .accessibilityIdentifier("focus.where")
        }
    }
}
