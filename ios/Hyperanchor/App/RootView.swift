import SwiftUI
import UIKit

/// Signed out: the sign-in screen. Signed in: the planner. Applies the appearance and accent everywhere.
/// At launch the app takes over from the launch screen (the "hy" sign in the middle of the page's color): the app draws
/// the same sign in the same place, then it fades away while the screen under it settles in.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var splash = true

    var body: some View {
        Group {
            if let store = model.store, let goals = model.goals, let habits = model.habits, let agent = model.agent, let speak = model.speak,
               let user = model.session.user {
                MainView(user: user)
                    .environment(store)
                    .environment(goals)
                    .environment(habits)
                    .environment(agent)
                    .environment(speak)
                    .transition(.opacity)
            } else {
                SignInView(splash: splash)
                    .transition(.opacity)
            }
        }
        .overlay {
            if splash {
                LaunchCurtain()
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.04)))
            }
        }
        .animation(.easeInOut(duration: 0.25), value: model.session.user == nil)
        .animation(.easeOut(duration: reduceMotion ? Tokens.Motion.reduced : 0.28), value: splash)
        .task {
            // The sign stands only until the page under it is drawn: nobody waits for a sign.
            await NextFrame.drawn()
            splash = false
        }
        .environment(\.narrowWindow, sizeClass == .compact)
        .environment(model.router)
        .environment(model.clock)
        .environment(model.prefs)
        .environment(model.toaster)
        .tint(.ink)
        .takesChanges()
        .onChange(of: model.prefs.appearance, initial: true) { _, appearance in
            WindowAppearance.apply(appearance)
        }
        .onOpenURL { url in
            // hyperanchor://today (the widget)
            guard url.host() == "today", model.store != nil else { return }
            model.router.closeAll()
            model.router.open(model.clock.today)
        }
        .onChange(of: phase) { _, phase in
            switch phase {
            case .active: model.becameActive()
            case .background: model.movedToBackground()
            default: break
            }
        }
    }
}

extension EnvironmentValues {
    /// The window is narrow — an iPhone, or an iPad's window made narrow: the phone's layout, whose controls take a
    /// finger's room (44, 36 and 32 points where a wide window keeps the web's 32 and 28). Read this, not the width
    /// class, to size a control: a popover or a sheet over a wide window is narrow itself, and keeps that window's
    /// measures.
    @Entry var narrowWindow = false
}

/// The launch screen, drawn by the app so it can fade away: the sign in the middle of the launch color, exactly where
/// and as large as the system's launch screen shows it (the same image).
private struct LaunchCurtain: View {
    var body: some View {
        ZStack {
            Color("LaunchBackground")
            Image("LaunchMark")
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Light or Dark (or, until one is picked, the device's setting) for every window of the app, sheets included.
@MainActor
enum WindowAppearance {
    static func apply(_ appearance: Preferences.Appearance?) {
        let style: UIUserInterfaceStyle = switch appearance {
        case .light: .light
        case .dark: .dark
        case nil: .unspecified
        }
        for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
            for window in scene.windows { window.overrideUserInterfaceStyle = style }
        }
    }
}
