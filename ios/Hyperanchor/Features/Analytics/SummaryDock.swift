import SwiftUI

/// Where the AI summary is, and whether it is open (`useSummaryDock` in SummaryDock.tsx). Beside the page (a wide iPad) it
/// stays the way it was left; over the page (an iPad with no room for both) and in a sheet (an iPhone) it opens only when
/// it is asked for, and closes when Analytics leaves the screen.
@MainActor
@Observable
final class SummaryDock {
    enum Place { case beside, over, sheet }

    static let shared = SummaryDock()

    fileprivate(set) var place = Place.sheet
    var asked = false
    /// The ring of liquid glass that the press on Summarize sends over the page and the sidebar together (over the sheet,
    /// on iPhone).
    let lens = LensDriver()
    /// The person has just opened or closed it: VoiceOver goes along, into it or back to its button.
    @ObservationIgnored fileprivate var turned = false

    func open(_ prefs: Preferences) -> Bool { place == .beside ? prefs.summaryOpen : asked }

    func show(_ open: Bool, _ prefs: Preferences) {
        animated(Motion.choose(Motion.out(), reduceMotion: UIAccessibility.isReduceMotionEnabled)) {
            asked = open && place != .beside
            if place != .sheet { prefs.summaryOpen = open }
        }
        turned = place != .sheet
    }
}

// MARK: - The sidebar

extension View {
    /// iPad, around the work area (the bar and the page): the AI summary in a sidebar on its right, on Analytics
    /// (`active`). Beside the page, the page makes room for it as it glides in; over the page, a tap beside it or Esc puts
    /// it away. Its lens rolls over the two together.
    func summaryDock(active: Bool) -> some View {
        modifier(SummarySidebar(active: active))
    }
}

private struct SummarySidebar: ViewModifier {
    let active: Bool
    @Environment(Preferences.self) private var prefs
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var area: CGFloat = 0
    /// How far its edge has been dragged, while a finger holds it.
    @GestureState private var drag: CGFloat = 0
    private let dock = SummaryDock.shared

    func body(content: Content) -> some View {
        let place: SummaryDock.Place = sizeClass != .regular ? .sheet : SummaryWidth.beside(area) ? .beside : .over
        let open = active && place == dock.place && dock.open(prefs)
        let over = place == .over
        // (What was chosen, or as much of it as there is room for: it comes back with the room.)
        let kept = SummaryWidth.fit(prefs.summaryWidth, in: area)
        let width = SummaryWidth.fit(kept - drag, in: area)
        content
            .padding(.trailing, open && !over ? width : 0)
            .overlay {
                if open && over {
                    // (The pages on the left step back too.)
                    Color.scrim
                        .padding(.leading, -400)
                        .ignoresSafeArea()
                        .onTapGesture(perform: close)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .trailing) {
                if open {
                    SummaryPanel(onClose: close)
                        .frame(width: width)
                        // (Over the page as the pages' panel on iPhone: what is under it dims, and no shadow.)
                        .background(over ? .sheetGray : .canvas)
                        .overlay(alignment: .leading) { edge(width: width, kept: kept, over: over) }
                        .background { if over { escape } }
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(over ? .isModal : [])
                        .accessibilityAction(.escape, close)
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .offset(x: over ? 48 : 0)))
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { area = $0 }
            .onChange(of: place, initial: true) { _, place in
                dock.place = place
                if place == .beside { dock.asked = false }
            }
            .lensSurface(dock.lens, enabled: active)
    }

    private func close() { dock.show(false, prefs) }

    /// Esc, too, puts it away over the page. (The button in its head answers to ].)
    private var escape: some View {
        Button("", action: close)
            .keyboardShortcut(.cancelAction)
            .opacity(0)
            .accessibilityHidden(true)
    }

    /// The edge it faces the page with (SidebarEdge.tsx): dragged, it makes the sidebar wider or narrower; a double tap
    /// sets it back.
    private func edge(width: CGFloat, kept: CGFloat, over: Bool) -> some View {
        SidebarEdge(held: drag != 0, over: over)
            .gesture(
                // (Measured in the window: the edge itself moves with the finger.)
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($drag) { value, drag, _ in drag = value.translation.width }
                    .onEnded { keep(kept - $0.translation.width, was: kept) }
            )
            // (Beside the drag: a finger moves a little as it taps.)
            .simultaneousGesture(TapGesture(count: 2).onEnded {
                animated(Motion.choose(Motion.out(), reduceMotion: reduceMotion)) { prefs.summaryWidth = SummaryWidth.usual }
            })
            .accessibilityElement()
            .accessibilityLabel(tr("AI summary width"))
            .accessibilityValue(num(Int(width)))
            .accessibilityAdjustableAction { way in keep(kept + (way == .increment ? 16 : -16), was: kept) }
            .accessibilityIdentifier("summary.edge")
    }

    /// What is on screen now is kept, unless nothing changed: then what was chosen stays.
    private func keep(_ width: CGFloat, was kept: CGFloat) {
        let width = SummaryWidth.fit(width, in: area)
        if width != kept { prefs.summaryWidth = width }
    }
}

/// The line between the page and the sidebar, with a small grip on it (inside, where the sidebar lies over the page) that
/// says it can be pulled: darker under the pointer, and while it is held. (The Roadmap's panel has the same.)
struct SidebarEdge: View {
    let held: Bool
    var over = false
    @State private var hovering = false

    var body: some View {
        let lit = held || hovering
        ZStack(alignment: .leading) {
            Rectangle().fill(held ? .ink3 : hovering ? .ink4 : .line).frame(width: 1).ignoresSafeArea(edges: .vertical)
            Capsule().fill(lit ? Color.ink : Color.checkRing.opacity(0.55)).frame(width: 3, height: 36).offset(x: over ? 4 : -1)
        }
        .frame(width: 16, alignment: .leading)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle().inset(by: -6))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: Tokens.Motion.fast), value: lit)
    }
}

// MARK: - The sheet

/// iPhone: the summary in a sheet from the bottom, half the screen at first, all of it with a pull. The lens plays over it.
struct SummarySheet: View {
    private let dock = SummaryDock.shared

    var body: some View {
        SummaryPanel(sheet: true) { dock.asked = false }
            .background(.elevated)
            .lensSurface(dock.lens)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .sheetSurface(.elevated)
    }
}

// MARK: - The button in the bar

/// The button in the bar that opens the summary (SummaryToggle.tsx): round glass as the arrows are, with Claude's spark in
/// it. The spark is an outline until the period on screen has a summary, and filled once it does; under the pointer it
/// turns a quarter; while Claude writes, it breathes and a short arc runs round the frame. ] opens it too.
struct SummaryToggle: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    private let dock = SummaryDock.shared

    var body: some View {
        let mark = SummaryBook.shared.mark(model.analytics.summary)
        GlassIconButton(label: AnalyticsWords.summary(mark)) {
            dock.show(true, model.prefs)
        } glyph: {
            SparkMark(filled: mark == .written, breathing: mark == .writing, turned: hovering, line: Icon.barLine)
                .frame(width: Icon.barSize, height: Icon.barSize)
        }
        .overlay { if mark == .writing && !reduceMotion { RunningArc() } }
        .onHover { hovering = $0 }
        .keyboardShortcut("]", modifiers: [])
        .help(tr("Show AI summary (])"))
        .accessibilityShowsLargeContentViewer { Label(tr("AI summary"), systemImage: Icon.ai) }
        .accessibilityIdentifier("summary.toggle")
        .goesAlong()
    }
}

/// A short arc of ink running round the button's frame, pale at its tail.
private struct RunningArc: View {
    var body: some View {
        TimelineView(.animation) { timeline in
            let turn = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.8) / 1.8
            Circle()
                .strokeBorder(AngularGradient(stops: [
                    .init(color: .clear, location: 0.53), .init(color: .ink4, location: 0.8), .init(color: .ink, location: 0.98),
                    .init(color: .clear, location: 1),
                ], center: .center), lineWidth: 1)
                .rotationEffect(.degrees(360 * turn - 90))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// VoiceOver comes here when the person opened the summary, or closed it.
    func goesAlong() -> some View { modifier(GoesAlong()) }
}

private struct GoesAlong: ViewModifier {
    @AccessibilityFocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityFocused($focused)
            // (Once it has come in: VoiceOver doesn't find what is still on its way.)
            .task {
                guard SummaryDock.shared.turned else { return }
                SummaryDock.shared.turned = false
                try? await Task.sleep(for: .seconds(Tokens.Motion.base))
                focused = true
            }
    }
}
