import SwiftUI

@main
struct MyFallCarApp: App {
    @StateObject private var game = GameState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(game)
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase != .active {
                game.saveNow(showToast: false)
            }
        }
    }
}
