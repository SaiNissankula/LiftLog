import SwiftData
import SwiftUI
import UserNotifications

@main
struct LiftLogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let container: ModelContainer
    @State private var session: WorkoutSession
    private let syncObserver: NSObjectProtocol
    /// Set when the store opened without iCloud, or not at all (#68).
    private let storeProblem: StoreProblem?

    init() {
        #if DEBUG && CLOUDKIT
        // Fill the CloudKit development schema before the Production deploy (#23).
        if ProcessInfo.processInfo.arguments.contains("-initCloudKitSchema") {
            do { try StoreLoader.initializeCloudKitSchema() } catch {
                print("CloudKit schema init failed: \(error)")
            }
        }
        #endif
        // Never crash on launch: fall back to local-only, then to an empty store with a
        // recovery screen.
        (container, storeProblem) = StoreLoader.open(cloud: CloudSync.enabled)
        if CloudSync.enabled, storeProblem == nil { SyncMonitor.shared.start() }
        SeedData.seedIfNeeded(container.mainContext)
        // IDs, merged library copies, history snapshots and one weight unit (#65, #66, #72).
        StoreMaintenance.run(container.mainContext)
        syncObserver = StoreMaintenance.runAfterSyncs(container)
        Feedback.prepare()
        let session = WorkoutSession(context: container.mainContext)
        #if DEBUG
        DemoData.loadIfRequested(container.mainContext, session: session)
        DemoData.importIfRequested(container.mainContext)
        #endif
        PhoneSync.shared.onCommand = { [weak session] in session?.handle($0) }
        PhoneSync.shared.activate()
        _session = State(initialValue: session)
    }

    var body: some Scene {
        WindowGroup {
            RootView(storeProblem: storeProblem)
                .environment(session)
                .tint(.liftGreen)
        }
        .modelContainer(container)
    }
}

/// iCloud sync needs the iCloud capability, which a paid developer account provides. App Store
/// (Release) builds turn it on; development builds on a free account keep data on the device.
enum CloudSync {
    static let container = LiftLogStore.cloudContainer
    static var enabled: Bool {
        #if CLOUDKIT
        true
        #else
        false
        #endif
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// In the app the pane and the in-app chime already say rest is over.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }
}

struct RootView: View {
    @Environment(WorkoutSession.self) private var session
    let storeProblem: StoreProblem?

    var body: some View {
        Group {
            if case .cannotOpen = storeProblem {
                StoreRecoveryView(problem: storeProblem!)
            } else if session.isActive {
                WorkoutView()
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 30)).combined(with: .scale(scale: 0.98)),
                        removal: .opacity.combined(with: .scale(scale: 0.98))))
            } else {
                HomeView()
                    .transition(.opacity)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) { StoreBanner(problem: storeProblem) }
        .animation(.snappy(duration: 0.25), value: session.isActive)
        .onChange(of: session.watchState, initial: true) { _, st in PhoneSync.shared.push(st) }
    }
}
