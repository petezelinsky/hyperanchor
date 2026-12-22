import SwiftUI
import UIKit

/// A task that was just said comes into the list out of the stars (src/components/voice/arrival.ts): a few hundred of them
/// leave the sky over the list as fine dust, drift down in an arc and settle on the letters of its title, first word to
/// last, and the words come up under them. With the sky gone (what lands after Done) they gather from the line of stars
/// that kept the task's place. All of it is drawn by one Canvas over the page (`ArrivalLayer`), which is there only while
/// something is falling. The first word can be read 0.2 s after the task is known, all of them within 0.4 s; with Reduce
/// Motion they simply fade in.
@MainActor
@Observable
final class Arrivals {
    /// The tasks coming into their rows right now.
    private(set) var tasks: [String: Arrival] = [:]
    /// The ones whose stars are on their way.
    private(set) var falling: [Arrival] = []

    func begin(_ id: String, _ way: Arrival.Way) {
        let arrival = Arrival(way) { [weak self] in self?.falling.append($0) }
        falling.removeAll { $0 === tasks[id] }
        tasks[id] = arrival
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(way.lasts))
            guard let self else { return }
            falling.removeAll { $0 === arrival }
            if tasks[id] === arrival { tasks[id] = nil }
        }
    }
}

/// One of them, from the moment it is known until its words stand there.
@MainActor
@Observable
final class Arrival: Identifiable {
    enum Way {
        /// Its stars fall out of the sky's circle, or (no sky) gather from the line that kept its place. `placed`: that
        /// line was there.
        case falls(from: SkyCircle?, placed: Bool)
        /// Its title, its day or both come into focus, where they are.
        case focuses(title: Bool, day: Bool)

        /// How long it takes from the first to the last of it, with a little to spare.
        fileprivate var lasts: Double {
            switch self {
            case .falls: 1
            case .focuses: 0.6
            }
        }
    }

    let way: Way
    /// Its words come up now.
    private(set) var shown = false
    /// Where its title is on the screen: the row may still be moving, or the page scrolling, and the stars land where the
    /// title is now.
    @ObservationIgnored private var title = CGRect.zero
    @ObservationIgnored private var stars: [FallingStar] = []
    @ObservationIgnored private var start = Date.distantFuture
    @ObservationIgnored private let fall: (Arrival) -> Void

    fileprivate init(_ way: Way, fall: @escaping (Arrival) -> Void) {
        self.way = way
        self.fall = fall
    }

    func show() {
        shown = true
    }

    /// Its title stands at `frame`. The first time, its letters are looked up (off the main thread), and the stars set off
    /// for them.
    func stands(at frame: CGRect, _ words: String, font: UIFont) {
        let first = title == .zero
        title = frame
        guard first, case .falls(let sky, let placed) = way else { return }
        Task {
            stars = await Task.detached(priority: .userInitiated) {
                FallingStar.fall(on: Letters.points(words, font: font, in: frame.size), of: frame, from: sky, placed: placed)
            }.value
            start = .now
            if !stars.isEmpty { fall(self) }
            shown = true
        }
    }

    /// The stars as they are at `date`, grouped by strength and size: one shape each.
    func draw(in context: inout GraphicsContext, at date: Date) {
        let t = date.timeIntervalSince(start)
        let sizes = FallingStar.sizes.count
        var groups = [Path](repeating: Path(), count: FallingStar.lights * sizes)
        for star in stars {
            guard let now = star.at(t, over: title.origin) else { continue }
            let r = FallingStar.sizes[now.size] / 2
            groups[min(FallingStar.lights - 1, Int(now.light * Double(FallingStar.lights))) * sizes + now.size]
                .addEllipse(in: CGRect(x: now.x - r, y: now.y - r, width: 2 * r, height: 2 * r))
        }
        for (i, path) in groups.enumerated() where !path.isEmpty {
            context.fill(path, with: .color(.ink.opacity((Double(i / sizes) + 0.6) / Double(FallingStar.lights))))
        }
    }
}

/// The sky's circle on the screen.
struct SkyCircle: Equatable {
    let center: CGPoint
    let radius: CGFloat
}

// MARK: - The stars

/// One star: where it leaves from (on the screen) and which way, where in the title it lands (from the title's corner) and
/// which way it comes there, when it leaves and how long it is on its way (seconds). `rest`: how bright it is until then.
struct FallingStar: Sendable {
    let from: CGPoint
    let off: CGVector
    let to: CGPoint
    let on: CGVector
    let leaves: Double
    let life: Double
    let size: Int
    let light: Double
    let rest: Double
    let phase: Double

    /// The most of them to a title.
    static let most = 320
    /// How finely strengths are grouped for drawing, and the sizes (points across).
    static let lights = 8
    static let sizes: [CGFloat] = [1.4, 1.9, 2.7]
    /// Between the sky's stars, and between the ones that keep a task's place.
    private static let pitch: CGFloat = 8
    /// For a star to go out once it has landed and the letters are there.
    private static let melt = 0.2

    /// The stars for the `letters` of a title at `title`.
    static func fall(on letters: [CGPoint], of title: CGRect, from sky: SkyCircle?, placed: Bool) -> [FallingStar] {
        guard let right = letters.last.map({ max(1, $0.x) }) else { return [] }
        let random = { (range: ClosedRange<Double>) in Double.random(in: range) }
        let grid = { (v: CGFloat) in (v / pitch).rounded() * pitch }
        // Where they leave from: all over the sky, more from its lower half; the ones on its left go to the first letters.
        var from = letters.map { letter -> CGPoint in
            guard let sky else {
                return CGPoint(x: title.minX + grid(letter.x / right * min(right, StarLine.most) + random(-8...8)), y: title.midY + grid(random(-10...10)))
            }
            let angle = random(0...Double.pi) * (random(0...1) < 0.7 ? 1 : -1)
            let far = random(0...1).squareRoot() * 0.8 * sky.radius
            return CGPoint(x: sky.center.x + grid(cos(angle) * far), y: sky.center.y + grid(sin(angle) * far))
        }
        if sky != nil { from = from.map { (at: $0, place: $0.x + random(-30...30)) }.sorted { $0.place < $1.place }.map(\.at) }
        // Down out of the sky first, then over, and down onto the letter.
        let wide = sky == nil ? 3.0 : 16
        var stars = zip(letters, from).map { letter, from -> FallingStar in
            let dx = title.minX + letter.x - from.x
            let dy = title.minY + letter.y - from.y
            let size = random(0...1)
            return FallingStar(from: from, off: CGVector(dx: dx * 0.12 + random(-wide...wide), dy: dy * random(0.3...0.5)),
                        to: letter, on: CGVector(dx: -dx * 0.16 + random(-wide...wide), dy: -dy * random(0.28...0.48)),
                        leaves: letter.x / right * 0.08 + random(0...0.05), life: (sky == nil ? 0.2 : 0.25) + random(0...0.08),
                        size: size < 0.14 ? 2 : size < 0.5 ? 1 : 0, light: random(0.4...0.9), rest: sky == nil ? 0.35 : 0, phase: random(0...6))
        }
        // The line that kept the place goes out as the others come down on it.
        if sky != nil, placed {
            for x in stride(from: pitch / 2, to: 200, by: pitch) {
                for row in -1...1 {
                    let to = CGPoint(x: x, y: title.height / 2 + CGFloat(row) * pitch)
                    stars.append(FallingStar(from: CGPoint(x: title.minX + x, y: title.minY + to.y), off: .zero, to: to, on: .zero, leaves: 0, life: 0.001,
                                      size: 0, light: 0.3 * (1 - x / 260), rest: 1, phase: 0))
                }
            }
        }
        return stars
    }

    /// Where it is `t` seconds in, with the title's corner at `corner`, and how bright (nil: not to be seen).
    func at(_ t: Double, over corner: CGPoint) -> (x: CGFloat, y: CGFloat, size: Int, light: Double)? {
        let age = t - leaves
        guard age >= 0 || rest > 0, age <= life + Self.melt else { return nil }
        let q = min(1, max(0, age / life))
        // It lights up as it leaves, twinkles on its way, is brightest as it lands, and goes out in the letter.
        let light = (rest + (1 - rest) * min(1, q * 3)) * (light + (1 - light) * q * q * q) * (0.86 + 0.14 * sin(t * 30 + phase))
            * (1 - max(0, age - life) / Self.melt)
        guard light >= 0.04 else { return nil }
        // Off softly, and softly down.
        let e = q < 0.5 ? 2 * q * q : 1 - 2 * (1 - q) * (1 - q)
        return (curve(from.x, off.dx, corner.x + to.x, on.dx, e), curve(from.y, off.dy, corner.y + to.y, on.dy, e), q > 0.85 ? 0 : size, light)
    }

    /// A point of the curve that leaves `a` toward `a + o` and comes to `b` from `b + i`.
    private func curve(_ a: CGFloat, _ o: CGFloat, _ b: CGFloat, _ i: CGFloat, _ q: CGFloat) -> CGFloat {
        let p = 1 - q
        return a * p * p * p + 3 * (a + o) * p * p * q + 3 * (b + i) * p * q * q + b * q * q * q
    }
}

/// Where the ink of a title is.
enum Letters {
    /// Points on the letters of `words`, set in a box of `size`, from its corner, left to right: `FallingStar.most` of them at most.
    static func points(_ words: String, font: UIFont, in size: CGSize) -> [CGPoint] {
        let scale: CGFloat = 2
        let width = Int((size.width * scale).rounded(.up))
        let height = Int((size.height * scale).rounded(.up))
        guard width > 8, height > 8 else { return [] }
        var ink = [UInt8](repeating: 0, count: width * height)
        ink.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return }
            // (UIKit draws from the top)
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            UIGraphicsPushContext(context)
            NSAttributedString(string: words, attributes: [.font: font])
                .draw(with: CGRect(origin: .zero, size: size), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            UIGraphicsPopContext()
        }
        var on: [CGPoint] = []
        for x in stride(from: 0.6, to: size.width, by: 1.3) {
            for y in stride(from: 0.6, to: size.height, by: 1.3) where ink[Int(y * scale) * width + Int(x * scale)] > 110 {
                on.append(CGPoint(x: x, y: y))
            }
        }
        // Evenly thinned out when there are too many.
        guard on.count > FallingStar.most else { return on }
        return (0..<FallingStar.most).map { on[$0 * on.count / FallingStar.most] }
    }
}

// MARK: - In the page

/// Where the stars are drawn: one Canvas over the whole window, there only while something is falling.
struct ArrivalLayer: View {
    let arrivals: Arrivals
    /// The layer's own place on the screen (the stars are in its points).
    @State private var origin = CGPoint.zero

    var body: some View {
        if !arrivals.falling.isEmpty {
            TimelineView(.animation) { timeline in
                Canvas { context, _ in
                    context.translateBy(x: -origin.x, y: -origin.y)
                    for arrival in arrivals.falling { arrival.draw(in: &context, at: timeline.date) }
                }
            }
            .onGeometryChange(for: CGPoint.self) { $0.frame(in: .global).origin } action: { origin = $0 }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

extension View {
    /// The title of the task `id`, set in the callout: when the task was just said, it comes up under the stars.
    func arrives(_ id: String?, title: String) -> some View { modifier(Arrives(id: id, title: title)) }

    /// What stands beside the title comes right after it.
    func arrivesAfterTitle(_ id: String?) -> some View { modifier(Arrives(id: id, title: nil)) }
}

private struct Arrives: ViewModifier {
    let id: String?
    let title: String?
    @Environment(SpeakModel.self) private var speak: SpeakModel?

    func body(content: Content) -> some View {
        // (nothing at all on the rows of any other task; and the words change over at once, whatever the list is doing)
        if let id, let arrival = speak?.arrivals.tasks[id] {
            content.modifier(ComesUp(arrival: arrival, title: title)).transition(.identity)
        } else {
            content.transition(.identity)
        }
    }
}

private struct ComesUp: ViewModifier {
    let arrival: Arrival
    let title: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        let shown = arrival.shown
        switch arrival.way {
        case .falls(let sky, let placed):
            if let title {
                content
                    // The words come up as the stars land, first to last.
                    .mask(alignment: .leading) {
                        GeometryReader { box in
                            Uncovering()
                                .offset(x: shown ? 0 : -box.size.width - Uncovering.edge)
                                .animation(.linear(duration: 0.23).delay(sky == nil ? 0.1 : 0.135), value: shown)
                        }
                    }
                    // (until they set off, the line that kept its place goes on)
                    .background(alignment: .leading) {
                        if placed, !shown { StarLine().frame(width: StarLine.most) }
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { arrival.stands(at: $0, title, font: font) }
            } else {
                content
                    .opacity(shown ? 1 : 0)
                    .animation(.easeOut(duration: Tokens.Motion.base).delay(0.2), value: shown)
            }
        case .focuses(let words, let day):
            let changed = title == nil ? day : words
            content
                .opacity(shown || !changed ? 1 : 0)
                .blur(radius: shown || !changed || reduceMotion ? 0 : 6)
                .animation(Motion.choose(Motion.out(Tokens.Motion.move), reduceMotion: reduceMotion), value: shown)
                .onAppear { arrival.show() }
        }
    }

    private var font: UIFont {
        UIFont.preferredFont(forTextStyle: .callout, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize)))
    }
}

/// All of a title, and a soft edge after it.
private struct Uncovering: View {
    static let edge: CGFloat = 64

    var body: some View {
        GeometryReader { box in
            HStack(spacing: 0) {
                Color.black.frame(width: box.size.width)
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.edge)
            }
        }
    }
}
