import SwiftUI

@main
struct ReadoutApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        if ScreenshotDemo.isActive { ScreenshotDemo.seed() }
        #endif
        ReadoutBackgroundRefresh.register()
        // Before the first scene: Apple Health may have relaunched the app in
        // the background to deliver new data.
        HealthBackgroundDelivery.update(
            connected: DashboardStore.connectedSources,
            ouraMethod: OuraConnectionMethod.stored
        )
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { ReadoutBackgroundRefresh.schedule() }
        }
    }
}
