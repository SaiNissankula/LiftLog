import Foundation

/// What the watch shows. The phone owns the workout; the watch is a remote for it.
nonisolated struct WatchState: Codable, Equatable, Sendable {
    var active = false
    var workoutName = ""
    var startedAt: Date?
    /// Exercise of the set the Tick button will log.
    var exercise = ""
    /// "Set 2 of 4", "Warmup", or "" when every set is done.
    var setTitle = ""
    var weight: Double = 0
    var reps = 0
    /// "yd" or "m" when the set is a carry; reps otherwise.
    var repsUnit: String?
    var unit = "lb"
    var hasSet = false
    var requiresWeight: Bool?
    var restStartedAt: Date?
    var restEndsAt: Date?
    /// "Switch sides" for the short rest between left and right.
    var restLabel: String?
    var doneSets = 0
    var totalSets = 0
    /// The routine the Action button would start next, shown on complications when idle.
    var upNext: String?
    /// Idle, with a program: "PPL + Upper · 2 of 6".
    var programLine: String?
    /// Idle, with a program: a rest day is next (the Start button still starts `upNext`).
    var restNext: Bool?

    var isResting: Bool { (restEndsAt ?? .distantPast) > Date() }

    var weightText: String {
        weight.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(weight)) : String(format: "%.1f", weight)
    }

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["state": data]
    }

    static func decode(_ dict: [String: Any]) -> WatchState? {
        guard let data = dict["state"] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchState.self, from: data)
    }
}

/// Commands the watch sends back.
nonisolated enum WatchCommand: Codable, Sendable {
    case tick
    case skipRest
    case adjustRest(Int)
    case adjustReps(Int)
    case adjustWeight(Int)
    /// The Action button: start the next routine, skip rest, or tick the next set. The phone decides.
    case press

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["command": data]
    }

    static func decode(_ dict: [String: Any]) -> WatchCommand? {
        guard let data = dict["command"] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchCommand.self, from: data)
    }
}

/// The watch app saves the latest state here for its complications, which run in a separate
/// process and can't use WatchConnectivity.
nonisolated enum ComplicationStore {
    static let group = "group.com.sainissankula.liftlog"
    private static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static func save(_ state: WatchState) {
        defaults.set(try? JSONEncoder().encode(state), forKey: "state")
    }

    static func load() -> WatchState {
        guard let data = defaults.data(forKey: "state"),
              let state = try? JSONDecoder().decode(WatchState.self, from: data) else { return WatchState() }
        return state
    }
}
