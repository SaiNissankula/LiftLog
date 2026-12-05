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
        Feedback.prepare()
        let session = WorkoutSession(context: container.mainContext)
        #if DEBUG
        DemoData.loadIfRequested(container.mainContext, session: session)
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
        .animation(.smooth(duration: 0.4), value: session.isActive)
        .onChange(of: session.watchState, initial: true) { _, st in PhoneSync.shared.push(st) }
    }
}
