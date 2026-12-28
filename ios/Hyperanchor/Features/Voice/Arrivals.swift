import os
import SwiftUI
import UIKit

/// What was said comes into the list, once (src/components/voice/arrival.ts): when the talk is over, the sky itself becomes
/// the new tasks. Its stars, just as they stood, flow into the list that appears under them and settle on the letters of
/// the titles, and the words come up as they land. No row moves meanwhile. It is drawn over the page by what draws the night
/// (`NightCore`), which it gets light under meanwhile.
///
/// A task that comes later still (a slow connection) has no sky to come from: it quietly comes into focus in its place.
@MainActor
@Observable
final class Arrivals {
    /// What is coming into its row, by task.
    private(set) var tasks: [String: Arrival] = [:]
    /// The sky's stars on their way.
    private(set) var flight: Flight?

    /// The foot of what can be seen of the list, in the window: a title under the bar there gets no stars.
    @ObservationIgnored var floor = CGFloat.infinity

    // MARK: Out of the sky

    /// The task is in the list, still behind the screen: its title waits there for the stars.
    func wait(for id: String) {
        tasks[id] = Arrival(.lands)
    }

    /// The titles of these tasks that can be seen, with their letters looked up (off the main thread). None with Reduce
    /// Motion: the page only fades in.
    func letters(of ids: [String]) async -> [Title] {
        guard !UIAccessibility.isReduceMotionEnabled else { return [] }
        let titles = ids.compactMap { tasks[$0]?.title }.filter { title in title.frame.map { $0.maxY > 0 && $0.midY < floor } ?? false }
        let set = titles.map { ($0.words, $0.font, $0.frame?.size ?? .zero) }
        let letters = await Task.detached(priority: .userInitiated) { set.map { Letters.points($0.0, font: $0.1, in: $0.2) } }.value
        for (title, letters) in zip(titles, letters) { title.letters = letters }
        return titles.filter { !$0.letters.isEmpty }
    }

    /// The sky becomes these titles. `sky`: its stars as they stand; from now on they are drawn on their way (`flight`).
    /// Answers how long it takes (seconds; 0: there is nothing to show it on).
    /// `dawn`: it gets light meanwhile, and in what is left of the dark they are light. `dark`: the page is dark as well.
    func land(on titles: [Title], from sky: [SkyEngine.Dot], dawn: Dawn? = nil, dark: Bool = false) -> Double {
        guard !titles.isEmpty, !sky.isEmpty, UIApplication.shared.applicationState != .background else {
            landed()
            return 0
        }
        let flight = Flight(sky, on: titles, dawn: dawn, dark: dark)
        self.flight = flight
        // (the ones out of sight are simply there)
        tasks = tasks.filter { _, arrival in arrival.way != .lands || titles.contains { $0 === arrival.title } }
        for arrival in tasks.values where arrival.way == .lands {
            arrival.show(after: titles.firstIndex { $0 === arrival.title }.map(flight.words) ?? 0)
        }
        return flight.lasts
    }

    /// How much longer the stars need (nil: none are on their way).
    var landsIn: Double? { flight?.left }

    /// The stars have landed, or aren't needed after all.
    func landed() {
        if flight != nil { flight = nil }
        if tasks.values.contains(where: { $0.way == .lands }) { tasks = tasks.filter { $0.value.way != .lands } }
    }

    // MARK: In sight

    /// A task that comes after the others: once its place has opened, it comes into focus there.
    func come(_ id: String) {
        begin(id, Arrival(.comes))
    }

    /// A task that has just been corrected comes into focus again: its title, or its day.
    func freshen(_ id: String, title: Bool, day: Bool) {
        if title || day { begin(id, Arrival(.freshens(title: title, day: day))) }
    }

    private func begin(_ id: String, _ arrival: Arrival) {
        tasks[id] = arrival
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.2))
            if let self, tasks[id] === arrival { tasks[id] = nil }
        }
    }
}

/// One of them: how it comes into its row.
@MainActor
@Observable
final class Arrival {
    enum Way: Equatable {
        case lands, comes
        case freshens(title: Bool, day: Bool)
    }

    let way: Way
    @ObservationIgnored let title = Title()
    /// Its words come up, so many seconds later.
    private(set) var shown = false
    private(set) var after = 0.0

    fileprivate init(_ way: Way) { self.way = way }

    fileprivate func show(after: Double = 0) {
        self.after = after
        shown = true
    }
}

/// A title in the list, as it stands in the window now (the list may be scrolling: the stars land where it is).
@MainActor
final class Title {
    /// Nil once its row has gone.
    var frame: CGRect? { didSet { if frame?.origin != oldValue?.origin { moved(frame?.origin) } } }
    /// (The stars on their way to it are told where it is now.)
    fileprivate var moved: (CGPoint?) -> Void = { _ in }
    var words = ""
    var font = UIFont.preferredFont(forTextStyle: .callout)
    /// Points on its letters, from its corner.
    var letters: [CGPoint] = []
    /// Where its last letter ends.
    var reach: CGFloat { letters.reduce(0) { max($0, $1.x) } }
}

// MARK: - The stars

/// The sky's stars on their way to the letters of the new titles.
final class Flight: Sendable {
    /// From the first star's start to the last one's end (seconds).
    let lasts: Double
    private let stars: [FlyingStar]
    private let dawn: Dawn?
    private let step: Double
    /// The page's ink, and the light it has for as long as it is dark.
    private let ink: SIMD4<Float>
    private static let inTheDark = tone(SpeakGround.isLight ? Tokens.ink.light : Tokens.ink.dark)
    /// Where the titles are now, and when it set off (with the first frame that is drawn, whatever else there was to do before it).
    private let now: OSAllocatedUnfairLock<(corners: [CGPoint?], start: Date, off: Bool)>

    private static func tone(_ c: RGBA) -> SIMD4<Float> { SIMD4(Float(c.red), Float(c.green), Float(c.blue), 1) }

    @MainActor
    init(_ sky: [SkyEngine.Dot], on titles: [Title], dawn: Dawn? = nil, dark: Bool = false) {
        self.dawn = dawn
        ink = Self.tone(dark ? Tokens.ink.dark : Tokens.ink.light)
        stars = FlyingStar.deal(sky, to: titles.map(\.letters), at: titles.map { $0.frame?.origin ?? .zero })
        step = FlyingStar.step(rows: titles.count)
        lasts = stars.reduce(0) { max($0, $1.over) }
        let now = OSAllocatedUnfairLock(initialState: (corners: titles.map { $0.frame?.origin }, start: Date.now, off: false))
        self.now = now
        for (row, title) in titles.enumerated() {
            title.moved = { corner in now.withLock { $0.corners[row] = corner } }
        }
    }

    /// When the words of the title in this row come up: as the stars come down on them.
    func words(_ row: Int) -> Double { FlyingStar.words(row: row, step: step) }

    var left: Double? {
        let left = lasts + now.withLock { $0.start }.timeIntervalSinceNow
        return left > 0 ? left : nil
    }

    func isOver(after time: Double) -> Bool { time >= lasts }

    /// The stars as they stand so long after they set off. How many there are.
    func write(_ out: UnsafeMutablePointer<NightStar>, most: Int, at t: Double) -> Int {
        let corners = now.withLock { now -> [CGPoint?] in
            if !now.off { (now.start, now.off) = (Date.now, true) }
            return now.corners
        }
        var count = 0
        for star in stars {
            guard count < most, let now = star.at(t, corners: corners) else { continue }
            // (Light for as long as it is dark under it, then in the page's ink; weaker in between, where neither would stand out.)
            let day = dawn?.light(at: now.x, now.y, after: t) ?? 1
            let strong = Float(now.a * (0.3 + 0.7 * abs(2 * day - 1)))
            out[count] = NightStar(at: SIMD2(Float(now.x), Float(now.y)), radius: Float(now.r), ink: strong, color: (day < 0.5 ? Self.inTheDark : ink) * strong)
            count += 1
        }
        return count
    }
}

/// A star on its way: where it stood, its radius and its strength there; the title it goes to (nil: none, it goes out where
/// it is) and its place in it, from the title's corner; how far aside its path bends; its radius in the letter; when it
/// leaves and how long it takes (seconds).
struct FlyingStar: Sendable {
    let x, y, r: Double
    var a: Double
    var to: Int?
    var tx = 0.0, ty = 0.0
    var bend = 0.0
    var end = 0.0
    var leaves: Double
    var life: Double

    /// At least so strong is a star that is worth moving; the most of them on their way, and the least for good letters.
    private static let seen = 0.03
    private static let most = 2800, least = 900
    /// Each task's stars leave a little after the ones of the task above it, all of them within so long.
    private static let rowApart = 0.08 * tempo, rowsApart = 0.32 * tempo
    /// Between the first letter's stars and the last one's, and how ragged that is.
    private static let across = 0.17 * tempo, ragged = 0.09 * tempo
    /// How long all of it takes, against the web's.
    fileprivate static let tempo = 0.52
    /// How long a star is on its way, and up to how much longer.
    private static let flight = 1.08 * tempo, more = 0.18 * tempo
    /// When, on that way, the words begin to come up under it.
    private static let near = 0.76
    private static let first = 0.06 * tempo
    /// A star goes out in its letter; the ones no letter needs go out where they are.
    private static let melt = 0.13, fade = 0.56 * tempo, rest = 0.22 * tempo
    /// Off at once, then a long soft landing: they are over the letters by the time the words come up.
    private static let flow = SkyMath.bezier(0.32, 0, 0.1, 1)

    static func step(rows: Int) -> Double { min(rowApart, rowsApart / Double(max(1, rows - 1))) }
    static func words(row: Int, step: Double) -> Double { first + Double(row) * step + flight * near }

    /// The stars keep their order on the way (the upper ones go to the first task, the left ones to its first letters), so
    /// nothing crosses and nothing scatters.
    static func deal(_ sky: [SkyEngine.Dot], to letters: [[CGPoint]], at corners: [CGPoint], random: () -> Double = { .random(in: 0...1) }) -> [FlyingStar] {
        var stars = sky.map { FlyingStar(x: $0.x, y: $0.y, r: $0.r, a: $0.a, leaves: random() * rest, life: fade) }
        let bright = stars.indices.filter { stars[$0].a > seen }.sorted { stars[$0].a > stars[$1].a }
        let all = Double(letters.reduce(0) { $0 + $1.count })
        guard !bright.isEmpty, all > 0 else { return stars }
        // The letters get as many as there are to give, every title as dense as the others.
        let share = min(1, Double(max(bright.count, least)) / all, Double(most) / all)
        let wanted = letters.map { $0.filter { _ in random() < share }.sorted { $0.x < $1.x } }
        let total = wanted.reduce(0) { $0 + $1.count }
        var going = Array(bright.prefix(total))
        // (more letters than stars: some come out of a star beside it on the way)
        while going.count < total {
            var twin = stars[bright[(going.count - bright.count) % bright.count]]
            twin.a = 0
            going.append(stars.count)
            stars.append(twin)
        }
        going.sort { stars[$0].y < stars[$1].y }
        let wide = letters.joined().reduce(1) { max($0, $1.x) }
        let step = step(rows: letters.count)
        var from = 0
        for (row, on) in wanted.enumerated() {
            let mine = going[from..<from + on.count].sorted { stars[$0].x < stars[$1].x }
            from += on.count
            for (i, letter) in zip(mine, on) {
                let far = hypot(corners[row].x + letter.x - stars[i].x, corners[row].y + letter.y - stars[i].y)
                stars[i].to = row
                stars[i].tx = letter.x
                stars[i].ty = letter.y
                stars[i].bend = far * 0.09 + (random() - 0.5) * 18
                stars[i].end = 0.5 + random() * 0.18
                stars[i].leaves = first + Double(row) * step + letter.x / wide * across + random() * ragged
                stars[i].life = flight + random() * more
            }
        }
        return stars
    }

    /// When it has gone out.
    var over: Double { leaves + life + (to == nil ? 0 : Self.melt) }

    /// Where it is `t` seconds after they set off, with the titles' corners where they are now (nil: not to be seen).
    func at(_ t: Double, corners: [CGPoint?]) -> (x: Double, y: Double, r: Double, a: Double)? {
        let age = t - leaves
        let q = min(1, max(0, age / life))
        guard let to else {
            let a = a * (1 - SkyMath.smooth(0, 1, q))
            return a < 0.01 ? nil : (x, y, r, a)
        }
        guard let corner = corners[to] else { return nil }
        let e = Self.flow(q)
        let a = (a + (0.85 - a) * e) * (1 - min(1, max(0, (age - life) / Self.melt)))
        guard a >= 0.01 else { return nil }
        let dx = corner.x + tx - x, dy = corner.y + ty - y
        let far = max(1, hypot(dx, dy))
        let aside = sin(.pi * e) * bend / far
        return (x + dx * e - dy * aside, y + dy * e + dx * aside, r + (end - r) * e, a)
    }
}

/// Where the ink of a title is.
enum Letters {
    /// Points on the letters of `words`, set in a box of `size`, from its corner.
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
        for y in stride(from: 0.5, to: size.height, by: 1) {
            for x in stride(from: 0.5, to: size.width, by: 1) where ink[Int(y * scale) * width + Int(x * scale)] > 110 {
                on.append(CGPoint(x: x, y: y))
            }
        }
        return on
    }
}

// MARK: - In the page

/// The parts of a task's row, each with its own way into sight.
enum ArrivingPart: Equatable {
    /// (Set in the callout.)
    case title(String)
    case notes, day
}

extension View {
    /// A part of the row of the task `id`: when the task was just said, it comes into sight with the others.
    func arrives(_ id: String?, _ part: ArrivingPart) -> some View { modifier(Arrives(id: id, part: part)) }
}

private struct Arrives: ViewModifier {
    let id: String?
    let part: ArrivingPart
    @Environment(SpeakModel.self) private var speak: SpeakModel?

    func body(content: Content) -> some View {
        // (nothing at all on the rows of any other task; and the words change over at once, whatever the list is doing)
        if let id, let arrival = speak?.arrivals.tasks[id] {
            content.modifier(ComesUp(arrival: arrival, part: part)).id(ObjectIdentifier(arrival)).transition(.identity)
        } else {
            content.transition(.identity)
        }
    }
}

private struct ComesUp: ViewModifier {
    let arrival: Arrival
    let part: ArrivingPart
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    /// How long a title takes to come up under the stars; and what stands beside it, once most of the title is there.
    private static let words = 0.54 * FlyingStar.tempo, rest = 0.36 * FlyingStar.tempo, restAfter = 0.324 * FlyingStar.tempo
    /// Out of a blur into focus.
    private static let focus = (late: 0.56, lateAfter: 0.2, again: 0.52)

    func body(content: Content) -> some View {
        let shown = arrival.shown
        switch (arrival.way, part) {
        case (.lands, .title(let words)):
            let title = arrival.title
            content
                .mask(alignment: .leading) {
                    Uncovering(done: shown ? 1 : 0, reach: title.reach)
                        .animation(.timingCurve(0.3, 0.3, 0.4, 1, duration: Self.words).delay(arrival.after), value: shown)
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    title.words = words
                    title.font = UIFont.preferredFont(forTextStyle: .callout, compatibleWith: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize)))
                    title.frame = frame
                }
                .onDisappear { title.frame = nil }
        case (.lands, _):
            content
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: Self.rest).delay(arrival.after + Self.restAfter), value: shown)
        case (.comes, _):
            content.modifier(comesIntoFocus(takes: Self.focus.late, after: Self.focus.lateAfter))
        case (.freshens(true, _), .title), (.freshens(_, true), .day):
            content.modifier(comesIntoFocus(takes: Self.focus.again, after: 0))
        default:
            content
        }
    }

    private func comesIntoFocus(takes: Double, after: Double) -> IntoFocus {
        IntoFocus(arrival: arrival, animation: reduceMotion ? Motion.reduced : .timingCurve(0.3, 0.3, 0.3, 1, duration: takes).delay(after), blur: reduceMotion ? 0 : 6)
    }

    private struct IntoFocus: ViewModifier {
        let arrival: Arrival
        let animation: Animation
        let blur: CGFloat

        func body(content: Content) -> some View {
            content
                .opacity(arrival.shown ? 1 : 0)
                .blur(radius: arrival.shown ? 0 : blur)
                .animation(animation, value: arrival.shown)
                .onAppear { arrival.show() }
        }
    }
}

/// What is there of a title already, first word to last: `done` of it (0…1), with a soft edge. `reach`: where its last
/// letter ends.
private struct Uncovering: View, Animatable {
    var done: Double
    let reach: CGFloat
    private static let edge: CGFloat = 120

    nonisolated var animatableData: Double {
        get { done }
        set { done = newValue }
    }

    var body: some View {
        HStack(spacing: 0) {
            Color.black.frame(width: reach)
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: Self.edge)
        }
        .offset(x: (done - 1) * (reach + Self.edge))
    }
}
