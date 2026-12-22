import SwiftUI
import UIKit

/// A round of the person's own length (FocusPanel.tsx `LengthDial`): the timer's tape, pulled out. A tick a minute under
/// a needle, and the figure above says where it stands. Turn the tape, tap a place on it, or press − and + (held, they
/// run); the timer behind follows, so closing the dial keeps the length. Start begins the round. From a keyboard: ← →
/// a minute (five with ⇧), Return starts, Esc closes. VoiceOver meets the figure and the tape as one thing with a
/// value: a swipe up or down is a minute.
struct LengthDial: View {
    @Binding var minutes: Int
    let start: () -> Void

    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .largeTitle) private var figure: CGFloat = 52

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    step(-1, symbol: "minus")
                    length.frame(maxWidth: .infinity)
                    step(1, symbol: Icon.plus)
                }
                tape
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Timer length")
            .accessibilityValue(Dates.plural(minutes, "minute"))
            .accessibilityAdjustableAction { turn(by: $0 == .increment ? 1 : -1) }
            .accessibilityIdentifier("focus.length")
            Button("Start", action: start)
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("focus.length.start")
        }
    }

    private var length: some View {
        VStack(spacing: 0) {
            Text(verbatim: "\(minutes)")
                .font(.system(size: figure, weight: .semibold))
                .tracking(-0.03 * figure)
                .monospacedDigit()
                .foregroundStyle(.ink)
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(minutes)))
                .animation(reduceMotion ? nil : Motion.out(Tokens.Motion.base), value: minutes)
            Text(minutes == 1 ? "minute" : "minutes")
                .font(.footnote)
                .foregroundStyle(.ink3)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    private func step(_ by: Int, symbol: String) -> some View {
        let last = minutes == (by < 0 ? Preferences.focusRange.lowerBound : Preferences.focusRange.upperBound)
        return StepKey(symbol: symbol, last: last) { turn(by: by) }
    }

    private var tape: some View {
        LengthTape(minutes: $minutes, turn: turn, start: start, close: { dismiss() })
            .frame(height: 52)
            .mask {
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.22),
                                       .init(color: .black, location: 0.78), .init(color: .clear, location: 1)],
                               startPoint: .leading, endPoint: .trailing)
            }
            .overlay(alignment: .top) {
                Capsule()
                    .fill(palette.accent)
                    .frame(width: 2, height: 26)
                    .offset(y: -3)
                    .allowsHitTesting(false)
            }
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Up or down by so many minutes; at an end it stays, and says nothing.
    private func turn(by steps: Int) {
        let next = min(max(minutes + steps, Preferences.focusRange.lowerBound), Preferences.focusRange.upperBound)
        guard next != minutes else { return }
        Haptics.step()
        minutes = next
    }
}

/// − or +: a minute as it is touched, and minute after minute while it is held, at the web's pace (the system's own
/// repeat takes two seconds to get going). At the end of the range its sign goes pale.
private struct StepKey: View {
    let symbol: String
    let last: Bool
    let step: () -> Void
    @State private var held = false

    var body: some View {
        Image(systemName: symbol)
            .font(.icon(Icon.barSize))
            .foregroundStyle(last ? .ink4 : .ink)
            .frame(width: 44, height: 44)
            .contentShape(Circle())
            .glassSurface(Circle())
            .onLongPressGesture(minimumDuration: .infinity, maximumDistance: 44) {} onPressingChanged: { pressing in
                held = pressing
                if pressing { step() }
            }
            .task(id: held) {
                guard held else { return }
                try? await Task.sleep(for: .milliseconds(380))
                while !Task.isCancelled {
                    step()
                    try? await Task.sleep(for: .milliseconds(70))
                }
            }
    }
}

/// iPhone: the dial in a glass sheet as tall as it is.
struct LengthDialSheet: View {
    @Binding var minutes: Int
    let start: () -> Void
    @State private var height: CGFloat = 256

    var body: some View {
        LengthDial(minutes: $minutes, start: start)
            .padding(20)
            // Its own height, whatever the sheet offers, for the sheet to be that tall.
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(maxHeight: .infinity, alignment: .top)
            .fittedSheet(height: height)
    }
}

/// The tape itself, a scroll view of iOS's own: the finger, the throw and the way it slows down are the system's. It
/// comes to rest on whole minutes.
private struct LengthTape: UIViewRepresentable {
    @Binding var minutes: Int
    let turn: (Int) -> Void
    let start: () -> Void
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    func makeUIView(context: Context) -> TapeView { TapeView(minute: minutes) }

    func updateUIView(_ view: TapeView, context: Context) {
        view.turned = { minutes = $0 }
        view.step = turn
        view.start = start
        view.close = close
        view.ticks.font = Self.numbers(typeSize)
        view.show(minutes, animated: !reduceMotion)
    }

    private static func numbers(_ size: DynamicTypeSize) -> UIFont {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
        let words = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: traits)
        return .monospacedDigitSystemFont(ofSize: words.pointSize, weight: .regular)
    }
}

final class TapeView: UIScrollView, UIScrollViewDelegate {
    /// How wide a minute is on the tape.
    static let gap: CGFloat = 10
    static let range = Preferences.focusRange

    /// A minute has come under the needle, by the finger.
    var turned: (Int) -> Void = { _ in }
    /// So many minutes up or down, by a key.
    var step: (Int) -> Void = { _ in }
    var start: () -> Void = {}
    var close: () -> Void = {}
    let ticks = TapeTicks()
    /// The minute under the needle.
    private(set) var minute: Int
    private var laidOut: CGSize = .zero
    /// The touch now down stopped a throw: it isn't a tap on a minute.
    private var caught = false

    init(minute: Int) {
        self.minute = minute
        super.init(frame: .zero)
        backgroundColor = .clear
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        scrollsToTop = false
        delegate = self
        addSubview(ticks)
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Where the tape stands with `minute` under the needle, in the middle of `width`; and the minute at a place on it.
    static func offset(of minute: Int, width: CGFloat) -> CGFloat {
        CGFloat(minute - range.lowerBound) * gap - width / 2
    }

    static func minute(at offset: CGFloat, width: CGFloat) -> Int {
        let ticks = Int(((offset + width / 2) / gap).rounded())
        return min(max(range.lowerBound + ticks, range.lowerBound), range.upperBound)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard laidOut != bounds.size else { return }
        laidOut = bounds.size
        contentSize = CGSize(width: CGFloat(Self.range.count - 1) * Self.gap, height: bounds.height)
        contentInset = UIEdgeInsets(top: 0, left: bounds.width / 2, bottom: 0, right: bounds.width / 2)
        ticks.frame = CGRect(origin: .zero, size: contentSize).insetBy(dx: -TapeTicks.margin, dy: 0)
        contentOffset.x = Self.offset(of: minute, width: bounds.width)
    }

    /// The minute was set elsewhere (− and +, a key, a tap, VoiceOver): the tape goes there. A throw still on its way
    /// ends where it is.
    func show(_ next: Int, animated: Bool) {
        guard next != minute else { return }
        minute = next
        guard laidOut != .zero else { return }
        if isDecelerating { setContentOffset(contentOffset, animated: false) }
        rest(animated: animated)
    }

    private func rest(animated: Bool) {
        let place = Self.offset(of: minute, width: bounds.width)
        guard animated else { return contentOffset.x = place }
        UIView.animate(springDuration: 0.3, bounce: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
            self.contentOffset.x = place
        }
    }

    // MARK: The finger

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard isTracking || isDragging || isDecelerating else { return }
        let now = Self.minute(at: contentOffset.x, width: bounds.width)
        guard now != minute else { return }
        minute = now
        Haptics.step()
        turned(now)
    }

    func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset target: UnsafeMutablePointer<CGPoint>) {
        target.pointee.x = Self.offset(of: Self.minute(at: target.pointee.x, width: bounds.width), width: bounds.width)
    }

    /// However it stopped (a throw caught by a touch too), it stands on a whole minute.
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) {
        if !willDecelerate { rest(animated: true) }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { rest(animated: true) }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        caught = isDecelerating
        return super.hitTest(point, with: event)
    }

    /// A tap brings the minute tapped under the needle.
    @objc private func tapped(_ tap: UITapGestureRecognizer) {
        let there = Self.minute(at: tap.location(in: self).x - bounds.width / 2, width: bounds.width)
        guard !caught, there != minute else { return }
        Haptics.step()
        turned(there)
    }

    // MARK: The keys

    override var canBecomeFirstResponder: Bool { true }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { becomeFirstResponder() }
    }

    override var keyCommands: [UIKeyCommand]? {
        var keys: [(String, UIKeyModifierFlags)] = [("\r", []), (UIKeyCommand.inputEscape, [])]
        for arrow in [UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputDownArrow, UIKeyCommand.inputUpArrow] {
            keys.append((arrow, []))
            keys.append((arrow, .shift))
        }
        return keys.map { input, modifiers in
            let command = UIKeyCommand(input: input, modifierFlags: modifiers, action: #selector(pressed))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    @objc private func pressed(_ command: UIKeyCommand) {
        let steps = command.modifierFlags.contains(.shift) ? 5 : 1
        switch command.input {
        case UIKeyCommand.inputLeftArrow, UIKeyCommand.inputDownArrow: step(-steps)
        case UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow: step(steps)
        case UIKeyCommand.inputEscape: close()
        default: start()
        }
    }
}

/// The tape's ticks, drawn once: the minutes, every fifth taller, the tens taller still with their number under them.
final class TapeTicks: UIView {
    /// Room past the first and the last minute, for half of a number.
    static let margin: CGFloat = 20

    var font = UIFont.preferredFont(forTextStyle: .caption2) {
        didSet { if font != oldValue { setNeedsDisplay() } }
    }

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func draw(_ rect: CGRect) {
        let ink = Tokens.ink.uiColor
        let words: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: Tokens.ink3.uiColor]
        for minute in TapeView.range {
            let x = Self.margin + CGFloat(minute - TapeView.range.lowerBound) * TapeView.gap
            let (tall, strength): (CGFloat, CGFloat) = minute % 10 == 0 ? (20, 1) : minute % 5 == 0 ? (14, 0.5) : (9, 0.26)
            ink.withAlphaComponent(strength).setFill()
            UIRectFillUsingBlendMode(CGRect(x: x - 0.5, y: 0, width: 1, height: tall), .normal)
            guard minute % 10 == 0 else { continue }
            let number = "\(minute)" as NSString
            let size = number.size(withAttributes: words)
            number.draw(at: CGPoint(x: x - size.width / 2, y: 28), withAttributes: words)
        }
    }
}
