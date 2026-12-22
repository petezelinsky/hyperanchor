import SwiftUI

// Speak and the app's own pages: the screen lies over them (`speaksOver`), the work area comes up under the sky and goes
// back with Done (`makesRoomForSpeak`), and the bars that stand where Speak's own things do give way (`givesWayToSpeak`).

extension View {
    /// Speak opens over this, the whole of the app's window. `phone`: there is no sidebar.
    func speaksOver(phone: Bool) -> some View { modifier(SpeaksOver(phone: phone)) }

    /// The work area: while the person speaks over their list it stands lower, right under what is said.
    func makesRoomForSpeak() -> some View { modifier(MakesRoom()) }

    /// A bar in the place of the sky, or of Done, while the person speaks over their list.
    func givesWayToSpeak() -> some View { modifier(GivesWay()) }
}

/// Where the window and the work area in it are. Read only while Speak is on the screen.
@MainActor
@Observable
final class SpeakPlace {
    fileprivate(set) var window = CGSize.zero
    /// What the system keeps nothing of its own in (the keyboard doesn't count).
    fileprivate(set) var safe = CGRect.zero
    fileprivate(set) var column = CGRect.zero
    fileprivate(set) var phone = true
    fileprivate(set) var line = SpeakRoom.line

    var room: SpeakRoom {
        SpeakRoom(window: window, insets: EdgeInsets(top: safe.minY, leading: safe.minX, bottom: window.height - safe.maxY, trailing: window.width - safe.maxX),
                  column: phone || column.width <= 0 ? 0...window.width : column.minX...column.maxX,
                  phone: phone, bar: phone ? PhoneTopBar.height : 0, line: line)
    }
}

private struct SpeaksOver: ViewModifier {
    let phone: Bool
    @Environment(SpeakModel.self) private var speak
    @ScaledMetric(relativeTo: .title2) private var line = SpeakRoom.line
    @State private var place = SpeakPlace()

    func body(content: Content) -> some View {
        content
            .environment(place)
            .background {
                ZStack {
                    Color.clear
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { place.safe = $0 }
                        .ignoresSafeArea(.keyboard)
                    Color.clear
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { place.window = $0 }
                        .ignoresSafeArea()
                }
                .accessibilityHidden(true)
            }
            .onChange(of: phone, initial: true) { _, phone in place.phone = phone }
            .onChange(of: line, initial: true) { _, line in place.line = line }
            .overlay {
                if let screen = speak.screen {
                    SpeakLayer(screen: screen, room: place.room)
                        .readsHardwareKeyboard()
                        // (from the window's corner; only the keyboard still makes itself room)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .ignoresSafeArea(.container)
                        .id(ObjectIdentifier(screen))
                        .transition(.opacity)
                }
            }
    }
}

private struct MakesRoom: ViewModifier {
    @Environment(SpeakModel.self) private var speak
    @Environment(SpeakPlace.self) private var place
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Reduce Motion: the page doesn't glide back, it fades in where it belongs.
    @State private var faded = false

    func body(content: Content) -> some View {
        let room = speak.stage == .off ? nil : place.room
        let down = speak.stage == .list || (speak.rising && reduceMotion) ? room?.gap ?? 0 : speak.rising ? room?.parked ?? 0 : 0
        content
            // What scrolls ends above Done, however low the page stands.
            .safeAreaPadding(.bottom, down == 0 ? 0 : (room?.gap ?? 0) + (place.phone ? 0 : SpeakRoom.button))
            // The page moves as one piece: its rows and texts keep their own places in it.
            .geometryGroup()
            .offset(y: down)
            .opacity(faded ? 0 : 1)
            // While Speak has the whole window, the page behind it is out of reach.
            .accessibilityHidden(speak.stage == .sky)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { if !place.phone { place.column = $0 } }
            .onChange(of: speak.stage) { was, now in
                guard reduceMotion, was == .list, now == .leaving else { return }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) { faded = true }
                withAnimation(Motion.reduced) { faded = false }
            }
            // Away from the day being spoken into, what was said stands where it belongs.
            .onChange(of: router.tab) { speak.pageChanged() }
            .onChange(of: router.selected) { speak.pageChanged() }
    }
}

private struct GivesWay: ViewModifier {
    @Environment(SpeakModel.self) private var speak

    func body(content: Content) -> some View {
        let away = speak.stage == .list || speak.rising
        content
            .opacity(away ? 0 : 1)
            .disabled(away)
            .allowsHitTesting(!away)
            .accessibilityHidden(away)
    }
}

// MARK: - The day's list

extension View {
    /// A day's list keeps what has just been said in sight, unless the person has just scrolled it themselves. (Set on the
    /// list.)
    func keepsSaidInView(_ proxy: ScrollViewProxy) -> some View { modifier(KeepsSaidInView(proxy: proxy)) }
}

private struct KeepsSaidInView: ViewModifier {
    let proxy: ScrollViewProxy
    @Environment(SpeakModel.self) private var speak
    /// When the person last had a finger on the list.
    @State private var touched = ContinuousClock.now - .seconds(60)

    /// After they have scrolled it, the list stays where they left it this long.
    private static let theirs: Duration = .seconds(3)

    private var newest: String? { speak.spoken?.waiting == true ? DayEntry.comingID : speak.spoken?.ids.last }

    func body(content: Content) -> some View {
        content
            .simultaneousGesture(DragGesture(minimumDistance: 4).onChanged { _ in touched = .now })
            .onChange(of: newest) { _, id in
                guard let id, speak.stage == .list, ContinuousClock.now - touched > Self.theirs else { return }
                withAnimation(TaskActions.motion(Motion.settle)) { proxy.scrollTo(id) }
            }
    }
}
