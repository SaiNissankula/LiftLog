import ActivityKit
import Foundation

/// Live Activity for the rest timer. Shared by the app and the widget extension,
/// so a closed phone on the bench still shows rest time on the outer screen.
nonisolated struct RestActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var endsAt: Date
        var startedAt: Date
        /// "Bench Press · set 3"
        var nextLabel: String
        /// "225 × 5"
        var nextTarget: String
    }

    var workoutName: String
}
