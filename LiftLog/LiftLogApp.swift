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
        let config = ModelConfiguration(schema: schema, cloudKitDatabase: .none)
        do {
            container = try ModelContainer(for: schema, configurations: config)
        } catch {
            fatalError("Could not open the LiftLog store: \(error)")
        }
        SeedData.seedIfNeeded(container.mainContext)
        let session = WorkoutSession(context: container.mainContext)
        #if DEBUG
        DemoData.loadIfRequested(container.mainContext, session: session)
        #endif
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

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// In the app the pane already shows rest is over, so only play the sound.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.sound]
    }
}

struct RootView: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        Group {
            if session.isActive {
                WorkoutView()
                    .transition(.move(edge: .bottom))
            } else {
                HomeView()
            }
        }
        .animation(.snappy, value: session.isActive)
    }
}
