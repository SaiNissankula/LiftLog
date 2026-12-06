import AppIntents
import Foundation
import SwiftData

/// One button for the whole workout: the iPhone Action button (via Shortcuts), the watch's
/// Action button (relayed from the watch), Siri and the Shortcuts app all land here.
extension WorkoutSession {
    enum ButtonOutcome {
        case started(String)
        case ticked(String)
        case skippedRest
        case allDone
    }

    /// Not working out: start the next routine. Resting: skip the rest. Otherwise: tick the next set.
    @discardableResult
    func actionButtonPress() -> ButtonOutcome {
        if !isActive {
            if let routine = upNextRoutine() {
                start(routine: routine)
            } else {
                startEmpty()
            }
            Feedback.tap()
            return .started(workout?.name ?? "Workout")
        }
        if isResting {
            skipRest()
            Feedback.tap()
            return .skippedRest
        }
        guard let set = tickTarget else { return .allDone }
        let name = set.workoutExercise?.name ?? "Set"
        tick(set)
        return .ticked("\(name) \(set.fullLabel)")
    }

    /// Routines run in rotation: the one after the routine you did last, in the order the home
    /// screen lists them. The first routine if you haven't done any yet; nil if none have exercises.
    func upNextRoutine() -> Routine? {
        let all = (try? context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let usable = all.filter { !$0.orderedItems.isEmpty }
        guard let last = usable.filter({ $0.lastPerformed != nil })
                .max(by: { $0.lastPerformed! < $1.lastPerformed! }),
              let i = usable.firstIndex(where: { $0 === last }) else { return usable.first }
        return usable[(i + 1) % usable.count]
    }
}

struct NextSetIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Set"
    static let description = IntentDescription(
        "Starts your next routine, skips the rest timer, or logs the next set, depending on where you are in the workout.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let session = WorkoutSession.shared else {
            return .result(dialog: "Open LiftLog once, then try again.")
        }
        switch session.actionButtonPress() {
        case .started(let name): return .result(dialog: "Started \(name)")
        case .ticked(let set): return .result(dialog: "Logged \(set)")
        case .skippedRest: return .result(dialog: "Rest skipped")
        case .allDone: return .result(dialog: "Every set is done")
        }
    }
}

struct LiftLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: NextSetIntent(),
                    phrases: ["Next set in \(.applicationName)", "Log a set in \(.applicationName)"],
                    shortTitle: "Next Set",
                    systemImageName: "checkmark.circle.fill")
    }
}
