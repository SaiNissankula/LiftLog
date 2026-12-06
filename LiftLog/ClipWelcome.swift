import SwiftData
import SwiftUI

/// Taking over from the App Clip (#97): on launch, import what the clip left in the app group,
/// then offer the routine on Start once.
enum ClipWelcome {
    /// The routine the Start card offers, by uid. Empty: no card.
    static let routineKey = "clipWelcomeRoutine"

    /// Imports every waiting handoff (the file is deleted after) and remembers the newest
    /// routine for the Start card. Safe on every launch: with nothing waiting it does nothing.
    @discardableResult
    static func importFromClip(_ context: ModelContext, directory: URL? = nil,
                               defaults: UserDefaults = .standard) -> [ClipImportResult] {
        let results = ClipHandoffStore.importAll(into: context, directory: directory)
        if let last = results.last {
            defaults.set(last.routine.uid, forKey: routineKey)
        }
        return results
    }
}

/// First on Start after the clip: start the routine you ran there, or dismiss. Inline, no popup.
struct ClipWelcomeCard: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @AppStorage(ClipWelcome.routineKey) private var routineUID = ""

    var body: some View {
        if !routineUID.isEmpty, let routine = routine {
            let last = (routine.workouts ?? []).filter { $0.endedAt != nil }.max { $0.startedAt < $1.startedAt }
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text("FROM THE APP CLIP")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Color.liftGreenText)
                    Text(routine.name).font(.title3.bold())
                    Text(last.map { "Your \($0.startedAt.formatted(.relative(presentation: .named))) workout is in History, and the routine is in Routines." }
                         ?? "The routine is in Routines.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 10) {
                        Button("Start \(routine.name)") {
                            routineUID = ""
                            session.start(routine: routine)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.liftGreen)
                        .foregroundStyle(.black)
                        .fontWeight(.semibold)
                        .disabled(routine.orderedItems.isEmpty)
                        Button("Dismiss") {
                            Feedback.tap()
                            withAnimation(.snappy(duration: 0.22)) { routineUID = "" }
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private var routine: Routine? {
        let uid = routineUID
        return try? context.fetch(FetchDescriptor<Routine>(predicate: #Predicate { $0.uid == uid })).first
    }
}

/// "Share routine": the routine as a one-slot share link. Without LiftLog installed the link
/// opens the App Clip; with it, the app (#97).
struct RoutineShareLink: View {
    let routine: Routine

    var body: some View {
        if let url = try? SharedProgram(routine: routine).messageURL() {
            ShareLink(item: url,
                      subject: Text(routine.name),
                      message: Text("Try my \(routine.name) routine in LiftLog")) {
                Label("Share routine", systemImage: "square.and.arrow.up")
            }
            .disabled(routine.orderedItems.isEmpty)
        }
    }
}
