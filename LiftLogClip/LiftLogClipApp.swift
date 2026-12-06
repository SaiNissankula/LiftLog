import SwiftData
import SwiftUI
import UserNotifications

/// The App Clip (#97): open a shared routine link, run that one routine with the full app's
/// workout screen, see the summary, get the app. The workout and routine wait in the app group
/// for the full app to take over.
@main
struct LiftLogClipApp: App {
    @UIApplicationDelegateAdaptor(ClipDelegate.self) private var delegate
    private let container: ModelContainer
    @State private var session: WorkoutSession
    @State private var clip: ClipModel

    init() {
        ClipModel.chooseDefaultUnit()
        // Local only: no iCloud in a clip. If the file can't open, a throwaway store still lets
        // the workout run; the handoff file is what reaches the full app.
        container = (try? LiftLogStore.container(cloud: false))
            ?? (try! LiftLogStore.container(cloud: false, inMemory: true))
        Feedback.prepare()
        let session = WorkoutSession(context: container.mainContext)
        let clip = ClipModel(context: container.mainContext)
        session.onSaved = { [weak clip] in clip?.workoutSaved($0) }
        _session = State(initialValue: session)
        _clip = State(initialValue: clip)
    }

    var body: some Scene {
        WindowGroup {
            ClipRootView()
                .environment(session)
                .environment(clip)
                .tint(.liftGreen)
                // A tapped link, QR code or App Clip card.
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                    clip.open(activity.webpageURL, workoutActive: session.isActive)
                }
                .onOpenURL { clip.open($0, workoutActive: session.isActive) }
                .onAppear {
                    #if DEBUG
                    // Simulator checks: `-clipURL <link>` stands in for the invocation.
                    if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-clipURL"),
                       i + 1 < ProcessInfo.processInfo.arguments.count {
                        clip.open(URL(string: ProcessInfo.processInfo.arguments[i + 1]), workoutActive: session.isActive)
                    }
                    // `-clipAutoStart`: press Start too.
                    if ProcessInfo.processInfo.arguments.contains("-clipAutoStart"), !session.isActive,
                       case .ready(let shared, let r) = clip.phase {
                        clip.start(shared, routine: r, session: session)
                    }
                    #endif
                }
        }
        .modelContainer(container)
    }
}

final class ClipDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    /// In the clip, like the app, the pane and the chime already say rest is over.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        []
    }
}
