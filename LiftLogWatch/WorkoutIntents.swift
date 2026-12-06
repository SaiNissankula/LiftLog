import AppIntents
import Foundation

/// Lets you pick LiftLog under Settings > Action Button > Workout on Apple Watch Ultra, like
/// other workout apps. The first press starts a workout; every press after that runs
/// `NextSetPressIntent` while the workout is going.
enum LiftWorkoutStyle: String, AppEnum {
    case strength

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout"
    static let caseDisplayRepresentations: [LiftWorkoutStyle: DisplayRepresentation] = [
        .strength: DisplayRepresentation(title: "Strength", subtitle: "Your next routine",
                                         image: .init(systemName: "dumbbell.fill")),
    ]
}

struct StartLiftLogWorkoutIntent: StartWorkoutIntent {
    static let title: LocalizedStringResource = "Start LiftLog Workout"

    /// Has to be a @Parameter, or Settings only offers "open app" for the button.
    @Parameter(title: "Workout")
    var workoutStyle: LiftWorkoutStyle

    static var suggestedWorkouts: [StartLiftLogWorkoutIntent] { [StartLiftLogWorkoutIntent(style: .strength)] }

    var displayRepresentation: DisplayRepresentation {
        LiftWorkoutStyle.caseDisplayRepresentations[workoutStyle] ?? "Strength"
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchDelegate.model.actionButtonPress()
        return .result(actionButtonIntent: NextSetPressIntent())
    }
}

/// Every press during the workout: skip rest if it's running, otherwise log the next set.
struct NextSetPressIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Set"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        WatchDelegate.model.actionButtonPress()
        return .result(actionButtonIntent: NextSetPressIntent())
    }
}
