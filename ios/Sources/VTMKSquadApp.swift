import SwiftUI

@main
struct VTMKSquadApp: App {
    @StateObject private var model = Model()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .preferredColorScheme(.dark)
                .onChange(of: scenePhase) { phase in if phase == .active { model.appBecameActive() } }
        }
    }
}
