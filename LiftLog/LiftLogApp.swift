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
    @State private var inbox = ProgramInbox()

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
        // What the App Clip logged before this install (#97). Before maintenance, so a workout
        // logged in another unit is converted with the rest.
        ClipWelcome.importFromClip(container.mainContext)
        // IDs, merged library copies, history snapshots and one weight unit (#65, #66, #72).
        StoreMaintenance.run(container.mainContext)
        syncObserver = StoreMaintenance.runAfterSyncs(container)
        Feedback.prepare()
        let session = WorkoutSession(context: container.mainContext)
        #if DEBUG
        DemoData.loadIfRequested(container.mainContext, session: session)
        DemoData.importIfRequested(container.mainContext)
        #endif
        ProgramSnapshotStore.sync(from: container.mainContext)
        PhoneSync.shared.onCommand = { [weak session] in session?.handle($0) }
        PhoneSync.shared.activate()
        _session = State(initialValue: session)
    }

    var body: some Scene {
        WindowGroup {
            RootView(storeProblem: storeProblem)
                .environment(session)
                .environment(inbox)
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
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(WorkoutSession.self) private var session
    let storeProblem: StoreProblem?
    @Environment(ProgramInbox.self) private var inbox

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
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) {
                StoreBanner(problem: storeProblem)
                WatchWorkoutBar()
            }
        }
        .animation(.snappy(duration: 0.25), value: session.isActive)
        .onChange(of: session.watchState, initial: true) { _, st in PhoneSync.shared.push(st) }
        .onOpenURL { url in inbox.handle(url: url, workoutActive: session.isActive) }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            ProgramSnapshotStore.sync(from: context)
            inbox.checkAppGroup(workoutActive: session.isActive)
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)) { _ in
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2.5))
                ProgramSnapshotStore.sync(from: context)
            }
        }
    }
}
