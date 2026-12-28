import SwiftUI

/// Focus's bar (FocusPanel.tsx's header): the way out on the left, where the day stands exactly in the middle, the timer's clock on the
/// right. In the middle a plain bar (a short one on a phone) and "3 of 15", or, short of room, the words alone. With the timer open there is only the way out of it, the
/// clock it came from, and nothing between them.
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
        let marks = FocusWhere.marks(barWidth: width)
        BarRow(spacing: 12) {
            LeaveButton(regular: regular, timer: clock.open) { if clock.open { clock.open = false } else { leave() } }
            ViewThatFits(in: .horizontal) {
                FocusWhere(done: done, total: total, finished: finished, marks: marks)
                FocusWhere(done: done, total: total, finished: finished, marks: .none)
            }
            .opacity(clock.open ? 0 : 1)
            .animation(.easeOut(duration: Tokens.Motion.fast), value: clock.open)
            .accessibilityHidden(clock.open)
            TimerButton(clock: clock)
        }
        .padding(.horizontal, 16)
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

/// The timer: a clock of the same kind as the cross at the other end. A tap opens it, another closes it.
private struct TimerButton: View {
    let clock: FocusClock

    var body: some View {
        // (A look at it twice a minute is enough for the minutes VoiceOver reads.)
        TimelineView(.periodic(from: clock.beat ?? .now, by: 30)) { context in
            GlassIconButton(label: clock.running ? "\(tr("Timer")), \(FocusTimer.left(clock.left(at: context.date)))" : tr("Set the timer"), size: 44) {
                clock.open.toggle()
            } glyph: {
                FocusSign(clock: clock)
            }
        }
        .accessibilityHint(clock.running && !clock.open ? tr("Change or stop it") : "")
        .accessibilityShowsLargeContentViewer { Label(tr("Timer"), systemImage: "clock") }
        .accessibilityIdentifier("focus.timer")
    }
}

/// The way out. On iPhone the round glass cross every sheet and bar of the app has, 44 points; on iPad "Leave focus", a
/// small capsule with its key on a keyboard. With the timer open it leaves the timer.
private struct LeaveButton: View {
    let regular: Bool
    let timer: Bool
    let action: () -> Void
    @Environment(\.showsKeyHints) private var keyHints

    private var words: String { timer ? tr("Close") : tr("Leave focus") }

    var body: some View {
        Group {
            if regular {
                Button(action: action) {
                    HStack(spacing: 8) {
                        Label(words, systemImage: Icon.close)
                        if keyHints { KeyHint(key: tr("Esc")) }
                    }
                }
                .buttonStyle(SecondaryButtonStyle(compact: true))
                .accessibilityLabel(words)
            } else {
                GlassIconButton(label: words, size: 44, action: action) {
                    Image(systemName: Icon.close).font(.icon(Icon.barSize - 2))
                }
            }
        }
        .accessibilityShowsLargeContentViewer { Label(words, systemImage: Icon.close) }
        .accessibilityIdentifier("focus.exit")
    }
}

/// Where the day stands (the web's `Where`): a plain bar that fills, and "3 of 7". Short of room, the words alone.
struct FocusWhere: View {
    enum Marks: Equatable {
        case bar(width: CGFloat)
        case none
    }

    let done: Int
    let total: Int
    let finished: Bool
    var marks = Marks.bar(width: 40)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 96 wide on a wide bar, 40 on a phone's.
    static func marks(barWidth: CGFloat) -> Marks { .bar(width: barWidth >= 480 ? 96 : 40) }

    var body: some View {
        if total > 0 {
            let at = min(done + 1, total)
            HStack(spacing: 10) {
                Group {
                    switch marks {
                    case .none:
                        EmptyView()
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
                Text(tr("{done} of {total}", ["done": num(finished ? total : at), "total": num(total)]))
                    .font(.footnote.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.ink3)
                    .lineLimit(1)
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(finished ? tr("All {total} done", ["total": num(total)]) : tr("Task {n} of {total}", ["n": num(at), "total": num(total)]))
            .accessibilityIdentifier("focus.where")
        }
    }
}
