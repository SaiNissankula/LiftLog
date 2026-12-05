import Foundation
import SwiftData

nonisolated enum Equipment: String, Codable, CaseIterable, Identifiable {
    case barbell, dumbbell, kettlebell, machine, cable, bodyweight, other
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    /// Held in the hand, one or two at a time: weight is logged per bell.
    var isHandWeight: Bool { self == .dumbbell || self == .kettlebell }
}

/// Unilateral exercises log each set as a left row and a right row.
nonisolated enum Side: String, Codable {
    case left = "L", right = "R"
    var word: String { self == .left ? "left" : "right" }
}

/// What a set measures besides weight.
nonisolated enum Tracking: String, Codable, CaseIterable, Identifiable {
    case reps, distance
    var id: String { rawValue }
    var label: String { self == .reps ? "Reps" : "Distance" }
}

nonisolated enum SetKind: String, Codable, CaseIterable, Identifiable {
    case warmup, working, drop, failure
    var id: String { rawValue }
    var short: String {
        switch self {
        case .warmup: "W"
        case .working: ""
        case .drop: "D"
        case .failure: "F"
        }
    }
    var label: String { rawValue.capitalized }
    /// Warmups never count for PRs or volume.
    var counts: Bool { self != .warmup }
}

nonisolated enum PRKind: String, Codable {
    case e1RM, weight, distance
    var label: String {
        switch self {
        case .e1RM: "Est. 1RM"
        case .weight: "Heaviest"
        case .distance: "Longest"
        }
    }
    var unit: String { self == .distance ? Units.distanceSymbol : Units.symbol }
}

@Model
final class Exercise {
    var name: String = ""
    var equipmentRaw: String = Equipment.barbell.rawValue
    var primaryMuscles: [String] = []
    var secondaryMuscles: [String] = []
    /// Only used by the plate loader. 0 means "not loaded with plates" (barbells), or an
    /// unweighted sled (plate-loaded machines).
    var barWeight: Double = 0
    /// Machines like a leg press or hack squat, loaded with plates.
    var plateLoaded: Bool = false
    /// Dumbbells and kettlebells: one bell (single-arm, suitcase carry) instead of a pair.
    var singleBell: Bool = false
    /// One side at a time (Bulgarian split squat, single-arm press): sets are logged as left + right.
    var unilateral: Bool = false
    /// Short rest between the left and right side. 0 goes straight to the other side.
    var sideRestSeconds: Int = 20
    /// Pin-loaded machines and cables: weight per plate in the stack. 0 means the unit's default.
    var stackStep: Double = 0
    var trackingRaw: String = Tracking.reps.rawValue
    var defaultRestSeconds: Int = 120
    var notes: String = ""
    /// Your own form cues, shown before a set.
    var cues: String = ""
    var isCustom: Bool = false
    var createdAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.exercise)
    var workoutExercises: [WorkoutExercise]? = []
    @Relationship(deleteRule: .cascade, inverse: \RoutineExercise.exercise)
    var routineItems: [RoutineExercise]? = []
    @Relationship(deleteRule: .cascade, inverse: \PersonalRecord.exercise)
    var records: [PersonalRecord]? = []

    init(name: String, equipment: Equipment, primary: [String], secondary: [String] = [],
         barWeight: Double = 0, rest: Int = 120, isCustom: Bool = false,
         singleBell: Bool = false, plateLoaded: Bool = false, tracking: Tracking = .reps,
         unilateral: Bool = false) {
        self.singleBell = singleBell
        self.unilateral = unilateral
        self.plateLoaded = plateLoaded
        self.trackingRaw = tracking.rawValue
        self.name = name
        self.equipmentRaw = equipment.rawValue
        self.primaryMuscles = primary
        self.secondaryMuscles = secondary
        self.barWeight = barWeight
        self.defaultRestSeconds = rest
        self.isCustom = isCustom
    }

    var equipment: Equipment {
        get { Equipment(rawValue: equipmentRaw) ?? .other }
        set { equipmentRaw = newValue.rawValue }
    }

    var tracking: Tracking {
        get { Tracking(rawValue: trackingRaw) ?? .reps }
        set { trackingRaw = newValue.rawValue }
    }

    var usesPlates: Bool { (equipment == .barbell && barWeight > 0) || (equipment == .machine && plateLoaded) }
    var usesHandWeights: Bool { equipment.isHandWeight }
    /// A pin-selected weight stack: cables, and machines not loaded with plates.
    var usesStack: Bool { equipment == .cable || (equipment == .machine && !plateLoaded) }
    var stackIncrement: Double { stackStep > 0 ? stackStep : Units.current.stackStep }

    /// How many of the logged weight you lift at once. Weight for dumbbells and kettlebells is per
    /// bell, so a pair counts twice toward volume.
    var bells: Int { usesHandWeights && !singleBell ? 2 : 1 }

    /// "Dumbbell", "Single dumbbell", "Kettlebells"… for lists.
    var equipmentLabel: String {
        guard usesHandWeights else { return equipment.label }
        return singleBell ? "Single \(equipment.rawValue)" : "\(equipment.label) pair"
    }

    var primaryMuscle: String { primaryMuscles.first ?? "Other" }

    /// Finished sessions of this exercise, newest first.
    var finishedSessions: [WorkoutExercise] {
        (workoutExercises ?? [])
            .filter { $0.workout?.endedAt != nil }
            .sorted { ($0.workout?.startedAt ?? .distantPast) > ($1.workout?.startedAt ?? .distantPast) }
    }

    func best(_ kind: PRKind) -> PersonalRecord? {
        (records ?? []).filter { $0.kind == kind }.max { $0.value < $1.value }
    }
}

@Model
final class Routine {
    var name: String = ""
    var createdAt: Date = Date()
    var notes: String = ""
    @Relationship(deleteRule: .cascade, inverse: \RoutineExercise.routine)
    var items: [RoutineExercise]? = []
    @Relationship(deleteRule: .nullify, inverse: \Workout.routine)
    var workouts: [Workout]? = []

    init(name: String) { self.name = name }

    var orderedItems: [RoutineExercise] { (items ?? []).sorted { $0.order < $1.order } }

    var lastPerformed: Date? {
        (workouts ?? []).compactMap(\.endedAt).max()
    }
}

@Model
final class RoutineExercise {
    var routine: Routine?
    var exercise: Exercise?
    var order: Int = 0
    var targetSets: Int = 3
    var repLow: Int = 8
    var repHigh: Int = 10
    var targetRPE: Double?
    var restSeconds: Int = 120
    /// Items sharing a group number are a superset.
    var supersetGroup: Int?

    init(exercise: Exercise, order: Int) {
        self.exercise = exercise
        self.order = order
        self.restSeconds = exercise.defaultRestSeconds
    }

    var repRangeLabel: String { repLow == repHigh ? "\(repLow)" : "\(repLow)–\(repHigh)" }
}

@Model
final class Workout {
    var name: String = "Workout"
    var startedAt: Date = Date()
    var endedAt: Date?
    var notes: String = ""
    var routine: Routine?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workout)
    var exercises: [WorkoutExercise]? = []

    init(name: String, routine: Routine? = nil) {
        self.name = name
        self.routine = routine
        self.startedAt = Date()
    }

    var ordered: [WorkoutExercise] { (exercises ?? []).sorted { $0.order < $1.order } }

    var completedSets: [SetEntry] { ordered.flatMap { $0.completedSets } }

    var volume: Double { completedSets.reduce(0) { $0 + $1.volume } }

    var duration: TimeInterval { (endedAt ?? Date()).timeIntervalSince(startedAt) }

    var prs: [PersonalRecord] {
        ordered.flatMap { $0.orderedSets.flatMap { $0.records ?? [] } }
    }
}

@Model
final class WorkoutExercise {
    var workout: Workout?
    var exercise: Exercise?
    var order: Int = 0
    var supersetGroup: Int?
    var restSeconds: Int = 120
    var repLow: Int?
    var repHigh: Int?
    var targetRPE: Double?
    var notes: String = ""
    @Relationship(deleteRule: .cascade, inverse: \SetEntry.workoutExercise)
    var sets: [SetEntry]? = []

    init(exercise: Exercise, order: Int) {
        self.exercise = exercise
        self.order = order
        self.restSeconds = exercise.defaultRestSeconds
    }

    var name: String { exercise?.name ?? "Exercise" }
    var orderedSets: [SetEntry] { (sets ?? []).sorted { $0.index < $1.index } }
    var completedSets: [SetEntry] { orderedSets.filter(\.isCompleted) }
    /// Sets as a lifter counts them: a left + right pair is one set, counted when the right is ticked.
    var completedSetCount: Int { completedSets.filter { $0.isSetMarker && $0.kind.counts }.count }

    /// The other side of a left/right pair.
    func partner(of set: SetEntry) -> SetEntry? {
        guard let side = set.side else { return nil }
        let sets = orderedSets
        guard let i = sets.firstIndex(where: { $0 === set }) else { return nil }
        let j = side == .left ? i + 1 : i - 1
        guard sets.indices.contains(j), sets[j].side != nil, sets[j].side != side else { return nil }
        return sets[j]
    }
    var nextOpenSet: SetEntry? { orderedSets.first { !$0.isCompleted } }
    var isDone: Bool { !orderedSets.isEmpty && orderedSets.allSatisfy(\.isCompleted) }

    var targetLabel: String? {
        guard exercise?.tracking != .distance, let lo = repLow, let hi = repHigh else { return nil }
        var s = lo == hi ? "\(lo) reps" : "\(lo)–\(hi) reps"
        if let r = targetRPE { s += " @ \(RPE.format(r))" }
        return s
    }

    /// The same exercise in the most recent finished workout (not this one).
    var previousSession: WorkoutExercise? {
        exercise?.finishedSessions.first { $0.workout !== workout }
    }

    /// Working-set number (warmups not counted), 1-based, for display.
    func workingNumber(of set: SetEntry) -> Int? {
        guard set.kind != .warmup else { return nil }
        // Left and right rows share a number.
        let working = orderedSets.filter { $0.kind != .warmup && $0.side == set.side }
        return (working.firstIndex { $0 === set } ?? 0) + 1
    }
}

@Model
final class SetEntry {
    var workoutExercise: WorkoutExercise?
    var index: Int = 0
    var kindRaw: String = SetKind.working.rawValue
    /// "L" or "R" for unilateral exercises, nil otherwise.
    var sideRaw: String?
    var weight: Double = 0
    var reps: Int = 0
    /// Carries: in yards (lb) or meters (kg), like weight follows the unit setting.
    var distance: Double = 0
    var rpe: Double?
    /// Non-nil means ticked. This timestamp is the event that drives the right pane.
    var completedAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \PersonalRecord.setEntry)
    var records: [PersonalRecord]? = []

    init(index: Int, kind: SetKind = .working, weight: Double = 0, reps: Int = 0, rpe: Double? = nil,
         distance: Double = 0) {
        self.index = index
        self.kindRaw = kind.rawValue
        self.weight = weight
        self.reps = reps
        self.rpe = rpe
        self.distance = distance
    }

    var kind: SetKind {
        get { SetKind(rawValue: kindRaw) ?? .working }
        set { kindRaw = newValue.rawValue }
    }
    var isCompleted: Bool { completedAt != nil }
    var side: Side? {
        get { sideRaw.flatMap(Side.init(rawValue:)) }
        set { sideRaw = newValue?.rawValue }
    }
    /// Counts as one set: every unsided row, and the right row of a pair.
    var isSetMarker: Bool { side != .left }
    /// " · left" for unilateral rows.
    var sideSuffix: String { side.map { " · \($0.word)" } ?? "" }
    var isDistance: Bool { workoutExercise?.exercise?.tracking == .distance }
    /// Distance sets have no rep max.
    var e1RM: Double { isDistance ? 0 : Lift.e1RM(weight: weight, reps: reps, rpe: rpe) }
    /// Weight × reps (× both bells for a pair). Carries and warmups don't count.
    var volume: Double {
        guard kind.counts, !isDistance else { return 0 }
        return weight * Double(reps) * Double(workoutExercise?.exercise?.bells ?? 1)
    }
    /// "225 × 5", or "70 × 40 yd" for a carry.
    var label: String {
        isDistance ? "\(Units.format(weight)) × \(Units.format(distance)) \(Units.distanceSymbol)"
                   : "\(Units.format(weight)) × \(reps)"
    }
    /// With the weight unit: "225 lb × 5", "70 lb × 40 yd".
    var fullLabel: String {
        isDistance ? "\(Units.format(weight)) \(Units.symbol) × \(Units.format(distance)) \(Units.distanceSymbol)"
                   : "\(Units.format(weight)) \(Units.symbol) × \(reps)"
    }
    /// Reps or distance, whichever this exercise measures.
    var amount: Double {
        get { isDistance ? distance : Double(reps) }
        set { if isDistance { distance = newValue } else { reps = Int(newValue) } }
    }
    var hasAmount: Bool { amount > 0 }
    /// For picking a session's best set: e1RM, or load × distance for a carry.
    var score: Double { isDistance ? weight * max(distance, 1) : e1RM }
    func value(for kind: PRKind) -> Double {
        switch kind {
        case .e1RM: e1RM
        case .weight: weight
        case .distance: isDistance ? distance : 0
        }
    }
}

@Model
final class PersonalRecord {
    var exercise: Exercise?
    var setEntry: SetEntry?
    var kindRaw: String = PRKind.e1RM.rawValue
    var value: Double = 0
    var weight: Double = 0
    var reps: Int = 0
    var achievedAt: Date = Date()

    init(exercise: Exercise, set: SetEntry, kind: PRKind, value: Double) {
        self.exercise = exercise
        self.setEntry = set
        self.kindRaw = kind.rawValue
        self.value = value
        self.weight = set.weight
        self.reps = set.reps
        self.achievedAt = set.completedAt ?? Date()
    }

    var kind: PRKind { PRKind(rawValue: kindRaw) ?? .e1RM }
    /// "315 lb", "80 yd".
    var valueText: String { "\(Units.format(kind == .e1RM ? value.rounded() : value)) \(kind.unit)" }
}
