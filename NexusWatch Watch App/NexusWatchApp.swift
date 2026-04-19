import SwiftData
import SwiftUI

@main
struct NexusWatch_Watch_AppApp: App {
    init() {
#if canImport(WatchConnectivity)
        WatchCompanionSyncService.shared.start(modelContainer: WatchPersistenceController.sharedModelContainer)
#endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(WatchPersistenceController.sharedModelContainer)
    }
}
