import SwiftData
import SwiftUI
import UserNotifications

@main
struct LiftLogApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let container: ModelContainer
    @State private var session: WorkoutSession

    init() {
        let schema = Schema([Exercise.self, Routine.self, RoutineExercise.self, Workout.self,
                             WorkoutExercise.self, SetEntry.self, PersonalRecord.self])
        let config = ModelConfiguration(schema: schema,
                                        cloudKitDatabase: CloudSync.enabled ? .private(CloudSync.container) : .none)
        do {
            container = try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("Could not open the LiftLog store: \(error)")
        }
        SeedData.seedIfNeeded(container.mainContext)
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
            RootView()
                .environment(session)
                .tint(.liftGreen)
        }
        .modelContainer(container)
    }
}

/// iCloud sync needs the iCloud capability, which a paid developer account provides. App Store
/// (Release) builds turn it on; development builds on a free account keep data on the device.
enum CloudSync {
    static let container = "iCloud.com.sainissankula.liftlog"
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

    var body: some View {
        Group {
            if session.isActive {
                WorkoutView()
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 30)).combined(with: .scale(scale: 0.98)),
                        removal: .opacity.combined(with: .scale(scale: 0.98))))
            } else {
                HomeView()
                    .transition(.opacity)
            }
        }
        .animation(.snappy(duration: 0.25), value: session.isActive)
        .onChange(of: session.watchState, initial: true) { _, st in PhoneSync.shared.push(st) }
    }
}
