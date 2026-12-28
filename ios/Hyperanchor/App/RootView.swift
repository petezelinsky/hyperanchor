import SwiftUI
import UIKit

/// Signed out: the sign-in screen. Signed in: the planner. Applies the appearance and accent everywhere.
/// At launch the app takes over from the launch screen, the logo in the middle of the page's color: the app has the same logo in the same
/// place, and it fades as the page comes (`LaunchCurtain`).
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var start = Start.drawing

    /// How far the start has come: the page is being drawn under the logo; the logo still stands; soon the page is seen; it begins to be
    /// seen; nothing is left of the logo.
    private enum Start: Int, Comparable {
        case drawing, showing, clearing, seen, over
        static func < (a: Start, b: Start) -> Bool { a.rawValue < b.rawValue }
    }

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
                // (It begins to come up a little before it is seen: what it has to get ready for that is done under the logo.)
                SignInView(splash: start < .clearing)
                    .transition(.opacity)
            }
        }
        .overlay {
            if start < .over { LaunchCurtain(drawn: start > .drawing).ignoresSafeArea() }
        }
        .animation(.easeInOut(duration: 0.25), value: model.session.user == nil)
        .task {
            // The logo stands while the page under it gets ready, and hardly longer: nobody waits for a logo.
            await NextFrame.drawn()
            start = .showing
            try? await Task.sleep(for: .seconds(LaunchCurtain.shows - 0.3))
            start = .clearing
            try? await Task.sleep(for: .seconds(0.3))
            start = .seen
            try? await Task.sleep(for: .seconds(LaunchCurtain.time - LaunchCurtain.shows + 0.1))
            start = .over
        }
        .environment(\.narrowWindow, sizeClass == .compact)
        .environment(\.launched, start >= .seen)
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
            // hyperanchor://focus (what Focus shows outside), hyperanchor://today (the widget)
            if url.host() == "focus" { return model.openFocus() }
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
