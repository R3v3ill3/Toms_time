import SwiftUI

@main
struct TomsTimeApp: App {
    @State private var model = Model()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onChange(of: phase, initial: true) { _, now in
                    if now == .active { model.wake() }
                }
        }
    }
}
