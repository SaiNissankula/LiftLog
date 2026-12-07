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
    /// The set the Tick button logs, so a command can say which set it meant (#67).
    var setUID: String?
    /// The phone's weight step, so the watch's quick preview matches what the phone saves.
    var weightStep: Double?
    /// RPE on the set up next, when logged (standalone watch workouts, #26).
    var rpe: Double?
    /// "last 135 × 8": the same set last session.
    var lastTime: String?
    /// The set on screen is already logged: Tick unticks it (standalone watch, 0.4).
    var setDone: Bool?
    /// ‹ › on the set screen can move (standalone watch, 0.4).
    var canBack: Bool?
    var canForward: Bool?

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

/// A command with what it needs to be run safely, at most once and only while it still applies
/// (#67). The watch may send the same envelope twice (a message, then the queued fallback).
nonisolated struct WatchEnvelope: Codable, Sendable {
    var id = UUID()
    var sentAt = Date()
    var command: WatchCommand
    /// For commands about a set: the set the watch was showing.
    var setUID: String?

    init(_ command: WatchCommand, setUID: String? = nil, sentAt: Date = Date()) {
        self.command = command
        self.setUID = setUID
        self.sentAt = sentAt
    }

    /// Commands that change a set, which must still be the set the watch showed.
    var targetsSet: Bool {
        switch command {
        case .tick, .adjustReps, .adjustWeight: true
        case .skipRest, .adjustRest, .press: false
        }
    }

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["envelope": data]
    }

    static func decode(_ dict: [String: Any]) -> WatchEnvelope? {
        guard let data = dict["envelope"] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchEnvelope.self, from: data)
    }
}

/// The phone's check before running a watch command: drops repeats, anything older than
/// `maxAge` (a tap queued while the phone was in a locker), and set commands aimed at a set
/// that's no longer the one up next.
nonisolated struct WatchCommandGate: Sendable {
    static let maxAge: TimeInterval = 30
    private var seen: [UUID] = []

    enum Verdict: Equatable { case run, duplicate, stale, wrongSet }

    mutating func check(_ e: WatchEnvelope, currentSetUID: String?, now: Date = Date()) -> Verdict {
        if seen.contains(e.id) { return .duplicate }
        seen.append(e.id)
        if seen.count > 200 { seen.removeFirst(seen.count - 200) }
        if now.timeIntervalSince(e.sentAt) > Self.maxAge { return .stale }
        if e.targetsSet, let target = e.setUID, target != currentSetUID { return .wrongSet }
        return .run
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
