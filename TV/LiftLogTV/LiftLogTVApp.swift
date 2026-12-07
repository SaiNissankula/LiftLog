import SwiftData
import SwiftUI
import UIKit

/// A read-only dashboard for the living-room TV. It opens the same iCloud store as the phone
/// and never writes to it: no seeding, no maintenance, no logging.
@main
struct LiftLogTVApp: App {
    private let container: ModelContainer

    init() {
        container = Self.openStore()
        #if DEBUG
        TVSampleData.loadIfRequested(container.mainContext)
        #endif
    }

    private static func openStore() -> ModelContainer {
        #if DEBUG
        if CommandLine.arguments.contains("-sample") {
            return try! LiftLogStore.container(cloud: false, inMemory: true)
        }
        #endif
        #if CLOUDKIT
        return StoreLoader.open(cloud: true).0
        #else
        return StoreLoader.open(cloud: false).0
        #endif
    }

    var body: some Scene {
        WindowGroup {
            DashboardView()
                .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        }
        .modelContainer(container)
    }
}
