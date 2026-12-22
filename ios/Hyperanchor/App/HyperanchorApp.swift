import SwiftUI

@main
struct HyperanchorApp: App {
    @State private var model = AppModel()

    init() { SheetBar.dress() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
        }
        .commands { AppCommands(model: model) }
    }
}
