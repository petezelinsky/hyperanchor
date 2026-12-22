import SwiftUI

extension View {
    /// Speak opens over this, the whole of the app's window. `inFocus`: this is Focus, which lies over the rest: opened there,
    /// Speak leaves them there. `bar`: how high the bar at the foot of the day's list is.
    func speaksOver(inFocus: Bool = false, bar: CGFloat = 0) -> some View { modifier(SpeaksOver(inFocus: inFocus, bar: bar)) }

    /// VoiceOver doesn't find what is in here while `away`; otherwise each thing says for itself whether it is there. (A plain
    /// `accessibilityHidden(false)` around them would bring back the ones that are hidden, a closed drawer's rows, say.
    /// Before iOS 18 there is no other: Speak being modal keeps VoiceOver to itself.)
    @ViewBuilder
    func outOfReach(_ away: Bool) -> some View {
        if #available(iOS 18, *) { accessibilityHidden(true, isEnabled: away) } else { self }
    }
}

private struct SpeaksOver: ViewModifier {
    let inFocus: Bool
    let bar: CGFloat
    @Environment(SpeakModel.self) private var speak
    @Environment(Router.self) private var router
    /// Measured from the start, so that the screen stands in its place in its first frame.
    @State private var window = SpeakWindow()

    func body(content: Content) -> some View {
        let here = speak.inFocus == inFocus
        content
            // While Speak has the whole window, the page behind it is out of reach.
            .outOfReach(here && speak.covers)
            .background {
                Color.clear
                    .onGeometryChange(for: SpeakWindow.self) { SpeakWindow($0) } action: { window = $0 }
                    .ignoresSafeArea(.keyboard)
                    .accessibilityHidden(true)
            }
            .overlay {
                if here, let screen = speak.screen {
                    SpeakLayer(screen: screen, window: window)
                        .readsHardwareKeyboard()
                        // (from the window's corner, however much of it the keyboard takes)
                        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
                        .ignoresSafeArea(.container)
                        .id(ObjectIdentifier(screen))
                        .transition(.identity)
                }
            }
            .overlay {
                if here { ArrivalLayer(arrivals: speak.arrivals) }
            }
            .onChange(of: window.size.height - window.insets.bottom - bar, initial: true) { _, floor in
                if !inFocus { speak.arrivals.floor = floor }
            }
            // Away from the day that was spoken into, what was said stands where it belongs.
            .onChange(of: router.tab) { speak.pageChanged() }
            .onChange(of: router.selected) { speak.pageChanged() }
    }
}

private extension SpeakWindow {
    init(_ proxy: GeometryProxy) {
        let insets = proxy.safeAreaInsets
        self.init(size: CGSize(width: proxy.size.width + insets.leading + insets.trailing, height: proxy.size.height + insets.top + insets.bottom), insets: insets)
    }
}
