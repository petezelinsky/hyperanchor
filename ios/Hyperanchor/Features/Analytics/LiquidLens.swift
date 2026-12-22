import SwiftUI
import UIKit

/// The liquid lens over Analytics (lens.ts on the web, from the zelinsky-liquid-lens recipe): pressing Summarize drops a
/// ring of liquid glass on the page that rolls out from the exact point pressed. A quick press gives a light ring;
/// holding presses a dent under the finger and lets a deeper, slightly wider ring go on release. About a second for the
/// ring itself.
///
/// As on the web, the ring plays on a picture of the page (taken when the finger comes down) laid over the page, and
/// uncovers the page itself behind it: whatever the press has changed is seen as the ring passes. (A shader bends one flat
/// image reliably, where the live page is drawn in many layers.) Scrolling under the picture ends it at once. With Reduce
/// Motion nothing plays.
///
/// The shader (`LiquidLens.metal`) needs the Metal toolchain to build; a build without it (`EXCLUDED_SOURCE_FILE_NAMES=
/// "*.metal"`) has no `default.metallib`, and then no picture is taken: a soft gray ring rolls out over the live page
/// instead, drawn by SwiftUI, with the same timing.
@MainActor
@Observable
final class LensDriver {
    /// The levers, at the recipe's defaults: a subtle ring.
    static let strength: Float = 12
    static let ring: Float = 64
    static let speed: Float = 520
    static let chroma: Float = 0.6
    static let boost: Float = 1.5
    static let chargeTime: Double = 0.8
    /// On a large page the ring dies down before it reaches the far side: this long, and the rest of the picture goes.
    static let longest: Double = 1.3

    /// Whether the app carries the lens's shader (a build without the Metal toolchain doesn't).
    static let shaderAvailable = Bundle.main.url(forResource: "default", withExtension: "metallib") != nil

    /// The page as it was when the finger came down; nil when nothing plays (and always without the shader).
    private(set) var picture: UIImage?
    /// Without the shader: the drawn ring plays over the live page.
    private(set) var drawn = false
    /// How far the ring travels: to the page's farthest corner.
    private(set) var reach: CGFloat = 0
    /// Where the press is, in the page's coordinates (`LensSpace`).
    private(set) var origin: CGPoint = .zero
    private(set) var pressedAt: Date?
    private(set) var releasedAt: Date?
    /// How deep the press was when it let go (0 a tap … 1 a full hold).
    private(set) var charge: Float = 0
    /// A press that didn't end on the button: the dent springs back without a ring.
    private(set) var ringless = false

    /// What the ring plays over: a view that stands in its place (to take its picture).
    @ObservationIgnored weak var area: UIView?
    /// The middle of the button, in the page's coordinates: where a press without a finger starts the ring.
    @ObservationIgnored var keyOrigin: CGPoint = .zero
    /// Where the page's content is (it moves when the page scrolls).
    @ObservationIgnored private var contentY: CGFloat = 0
    @ObservationIgnored private var pictureY: CGFloat = 0
    @ObservationIgnored private var ending: Task<Void, Never>?

    var holding: Bool { pressedAt != nil }

    /// The finger comes down: the picture is taken and dented under the finger while it's held.
    func press(at point: CGPoint) {
        // While a ring rolls, no other begins. (A quick tap may reach the button first, and only then come here: its ring
        // has just left the button's middle, and starts from the finger instead.)
        if let releasedAt, !ringless, picture != nil || drawn {
            if Date.now.timeIntervalSince(releasedAt) < 0.1 { origin = point }
            return
        }
        ending?.cancel()
        if Self.shaderAvailable {
            guard let picture = takePicture() else { return }
            self.picture = picture
        } else {
            guard let area, min(area.bounds.width, area.bounds.height) >= 8 else { return }
            drawn = true
        }
        pictureY = contentY
        origin = point
        pressedAt = .now
        releasedAt = nil
        ringless = false
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
    }

    /// The press ends on the button: the ring rolls out from where it was.
    func release() {
        guard let pressed = pressedAt else { return }
        charge = Self.charge(held: Date.now.timeIntervalSince(pressed))
        UIImpactFeedbackGenerator(style: charge > 0.5 ? .medium : .light).impactOccurred()
        let ring = Double(Self.ring * (1 + 0.4 * charge))
        let size = area?.bounds.size ?? .zero
        reach = hypot(max(origin.x, size.width - origin.x), max(origin.y, size.height - origin.y))
        end(after: min(Self.longest, (Double(reach) + ring * 2.2) / Double(Self.speed)), ringless: false)
    }

    /// The press didn't end on the button: no ring, the dent springs back.
    func cancel() {
        guard let pressed = pressedAt else { return }
        charge = Self.charge(held: Date.now.timeIntervalSince(pressed))
        end(after: 0.3, ringless: true)
    }

    /// A press without a finger (VoiceOver, a keyboard): a light ring from the button's middle.
    func tap() {
        press(at: keyOrigin)
        release()
    }

    /// The page's content moved (a scroll): a picture of where it was would show the wrong page, so the ring stops.
    func contentMoved(to y: CGFloat) {
        contentY = y
        if picture != nil || drawn, abs(y - pictureY) > 0.5 { stop(fade: false) }
    }

    /// Ends whatever plays (the page went away, or it scrolled).
    func stop(fade: Bool = true) {
        ending?.cancel()
        pressedAt = nil
        // (The ring rolls on in what fades: stopped, the picture would be whole again for a moment.)
        if !fade { releasedAt = nil }
        guard picture != nil || drawn else { return }
        withAnimation(fade ? .easeOut(duration: Tokens.Motion.base) : nil) {
            picture = nil
            drawn = false
        }
    }

    private func end(after seconds: Double, ringless: Bool) {
        pressedAt = nil
        self.ringless = ringless
        releasedAt = .now
        ending?.cancel()
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            // What is left of the picture fades into the page.
            self?.stop(fade: true)
        }
    }

    /// The page as it is on screen now, from the window (everything in it, as drawn): as large as it is laid out, pixel for
    /// pixel as it is seen. (The two differ in a sheet that doesn't reach the screen's edges: iOS draws it a little smaller.)
    private func takePicture() -> UIImage? {
        guard let area, let window = area.window, min(area.bounds.width, area.bounds.height) >= 8 else { return nil }
        let seen = area.convert(area.bounds, to: window)
        let scale = seen.width / area.bounds.width
        guard scale > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = window.traitCollection.displayScale * scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: area.bounds.size, format: format).image { _ in
            window.drawHierarchy(in: CGRect(x: -seen.minX / scale, y: -seen.minY / scale,
                                            width: window.bounds.width / scale, height: window.bounds.height / scale), afterScreenUpdates: false)
        }
    }

    private static func charge(held seconds: Double) -> Float {
        let c = Float(min(1, max(0, seconds) / chargeTime))
        return 1 - (1 - c) * (1 - c)
    }

    /// The shader's inputs at `date`.
    func uniforms(at date: Date) -> (t: Float, press: Float, amp: Float, ring: Float) {
        if let pressed = pressedAt {
            return (-1, Self.charge(held: date.timeIntervalSince(pressed)), 0, Self.ring)
        }
        guard let released = releasedAt else { return (-1, 0, 0, Self.ring) }
        let t = Float(date.timeIntervalSince(released))
        let c = charge
        if ringless { return (-1, c * exp(-t * 9), 0, Self.ring) }
        let press = c * exp(-t * 9) + sin(.pi * min(1, max(0, t) / 0.45)) * 0.5 * (1 - c)
        return (t, press, Self.strength * (1 + Self.boost * c), Self.ring * (1 + 0.4 * c))
    }
}

/// The coordinate space of what the ring plays over (the work area with the sidebar, or the sheet): presses are measured
/// in it.
enum LensSpace {
    static let name = "analytics.lens"
}

extension View {
    /// The area the lens plays over: its coordinate space, its picture's place, and the ring. `enabled` false: it
    /// keeps its place in the hierarchy but leaves the lens to another area (the iPhone's summary sheet).
    func lensSurface(_ driver: LensDriver, enabled: Bool = true) -> some View {
        coordinateSpace(.named(LensSpace.name))
            // (To the very bottom, under the home indicator: a picture that ended above it would show its edge as it bends.)
            .background(LensArea(driver: driver, enabled: enabled).ignoresSafeArea(edges: .bottom))
            .overlay(alignment: .topLeading) {
                if enabled { LensOverlay(driver: driver) }
            }
            .onDisappear { if enabled { driver.stop(fade: false) } }
    }

    /// What scrolls there: when it moves, the ring stops. (`enabled`: as above.)
    func lensContent(_ driver: LensDriver, enabled: Bool = true) -> some View {
        onGeometryChange(for: CGFloat?.self) { enabled ? $0.frame(in: .named(LensSpace.name)).minY : nil } action: { y in
            if let y { driver.contentMoved(to: y) }
        }
    }

    /// Makes this button press the lens: the dent while held, the ring when it's released on the button. A press that
    /// turns into a scroll lets go without a ring. `enabled` false: the press does nothing.
    func pressesLens(_ driver: LensDriver, enabled: Bool) -> some View {
        modifier(LensPress(driver: driver, enabled: enabled))
    }
}

/// The picture of the page with the ring playing over it.
private struct LensOverlay: View {
    let driver: LensDriver
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let picture = driver.picture, !reduceMotion {
            TimelineView(.animation) { context in
                let u = driver.uniforms(at: context.date)
                Image(uiImage: picture)
                    .resizable()
                    .frame(width: picture.size.width, height: picture.size.height)
                    .layerEffect(
                        ShaderLibrary.liquidLens(
                            .float2(picture.size), .float2(driver.origin), .float(u.t), .float(u.press), .float(u.amp), .float(u.ring),
                            .float(LensDriver.speed), .float(LensDriver.chroma)
                        ),
                        maxSampleOffset: .zero
                    )
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
        } else if driver.drawn, !reduceMotion {
            DrawnRing(driver: driver)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }
}

/// The ring without the shader: a soft band of gray rolling out from the press, as wide as the lens's ring, fading as it
/// reaches the page's far corner, with a thin, sharper edge at its front; held, a soft dent under the finger.
private struct DrawnRing: View {
    let driver: LensDriver

    var body: some View {
        TimelineView(.animation) { context in
            let u = driver.uniforms(at: context.date)
            Canvas { g, size in
                let o = driver.origin
                if u.press > 0.01 {
                    let r = CGFloat(18 + 14 * u.press)
                    var dent = g
                    dent.addFilter(.blur(radius: 10))
                    dent.fill(Path(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2)),
                              with: .color(.ink.opacity(Double(0.07 * u.press))))
                }
                guard u.t >= 0 else { return }
                let r = CGFloat(u.t) * CGFloat(LensDriver.speed)
                let reach = max(driver.reach, 1)
                let fade = Double(max(0, 1 - r / (reach + CGFloat(u.ring))))
                let strength = Double(min(1, u.amp / LensDriver.strength / 2.5)) * 0.6 + 0.4
                let width = CGFloat(u.ring) * 0.55
                let circle = Path(ellipseIn: CGRect(x: o.x - r, y: o.y - r, width: r * 2, height: r * 2))
                var band = g
                band.addFilter(.blur(radius: width * 0.35))
                band.stroke(circle, with: .color(.ink.opacity(0.07 * fade * strength)), lineWidth: width)
                let front = Path(ellipseIn: CGRect(x: o.x - r - width / 2, y: o.y - r - width / 2, width: r * 2 + width, height: r * 2 + width))
                g.stroke(front, with: .color(.ink.opacity(0.12 * fade * strength)), lineWidth: 1)
            }
        }
    }
}

/// Stands where the ring plays, and tells the lens so. (The sheet and the page share the lens: one that leaves, or is off,
/// doesn't take it from the other.)
private struct LensArea: UIViewRepresentable {
    let driver: LensDriver
    let enabled: Bool

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        if enabled { driver.area = view } else if driver.area === view { driver.area = nil }
    }
}

private struct LensPress: ViewModifier {
    let driver: LensDriver
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Down on the button: goes by itself when something else takes the touch over (a scroll), which `onEnded` doesn't hear.
    @GestureState private var down = false
    /// The press is known to the lens, or was given up.
    @State private var begun = false

    func body(content: Content) -> some View {
        content
            // (Heard as the touch itself is, not when the views come to be drawn: a quick tap is over by then, and its ring
            // would be taken for a press that let go.)
            .simultaneousGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .named(LensSpace.name))
                    .updating($down) { _, down, _ in down = true }
                    .onChanged { value in
                        if !begun {
                            begun = true
                            if enabled && !reduceMotion { driver.press(at: value.startLocation) }
                        } else if hypot(value.translation.width, value.translation.height) > 10 {
                            driver.cancel()
                        }
                    }
                    .onEnded { _ in letGo() }
            )
            .onGeometryChange(for: CGPoint.self) { g in
                let f = g.frame(in: .named(LensSpace.name))
                return CGPoint(x: f.midX, y: f.midY)
            } action: { driver.keyOrigin = $0 }
            .onChange(of: down) { _, down in
                if !down { letGo() }
            }
    }

    /// The button's own action releases the ring when the press ends on it; whatever else ended the press lets go without
    /// one.
    private func letGo() {
        begun = false
        Task { @MainActor in
            if driver.holding { driver.cancel() }
        }
    }
}
