import Foundation
import SwiftData

public nonisolated enum Equipment: String, Codable, CaseIterable, Identifiable, Sendable {
    case barbell, dumbbell, kettlebell, machine, cable, bodyweight, other
    public var id: String { rawValue }
    public var label: String { rawValue.capitalized }
    /// Held in the hand, one or two at a time: weight is logged per bell.
    public var isHandWeight: Bool { self == .dumbbell || self == .kettlebell }
}

/// Unilateral exercises log each set as a left row and a right row.
public nonisolated enum Side: String, Codable, Sendable {
    case left = "L", right = "R"
    public var word: String { self == .left ? "left" : "right" }
}

/// What a set measures besides weight.
public nonisolated enum Tracking: String, Codable, CaseIterable, Identifiable, Sendable {
    case reps, distance
    public var id: String { rawValue }
    public var label: String { self == .reps ? "Reps" : "Distance" }
}

public nonisolated enum SetKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case warmup, working, drop, failure
    public var id: String { rawValue }
    public var short: String {
        switch self {
        case .warmup: "W"
        case .working: ""
        case .drop: "D"
        case .failure: "F"
        }
    }
    public var label: String { rawValue.capitalized }
    /// Warmups never count for PRs or volume.
    public var counts: Bool { self != .warmup }
}

public nonisolated enum PRKind: String, Codable, Sendable {
    case e1RM, weight, distance
    public var label: String {
        switch self {
        case .e1RM: "Est. 1RM"
        case .weight: "Heaviest"
        case .distance: "Longest"
        }
    }
    public var unit: String { self == .distance ? Units.distanceSymbol : Units.symbol }
}

@Model
public final class Exercise {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var name: String = ""
    public var equipmentRaw: String = Equipment.barbell.rawValue
    public var primaryMuscles: [String] = []
    public var secondaryMuscles: [String] = []
    /// Only used by the plate loader. 0 means "not loaded with plates" (barbells), or an
    /// unweighted sled (plate-loaded machines).
    public var barWeight: Double = 0
    /// Machines like a leg press or hack squat, loaded with plates.
    public var plateLoaded: Bool = false
    /// Dumbbells and kettlebells: one bell (single-arm, suitcase carry) instead of a pair.
    public var singleBell: Bool = false
    /// One side at a time (Bulgarian split squat, single-arm press): sets are logged as left + right.
    public var unilateral: Bool = false
    /// Short rest between the left and right side. 0 goes straight to the other side.
    public var sideRestSeconds: Int = 20
    /// Pin-loaded machines and cables: weight per plate in the stack. 0 means the unit's default.
    public var stackStep: Double = 0
    public var trackingRaw: String = Tracking.reps.rawValue
    public var defaultRestSeconds: Int = 120
    public var notes: String = ""
    /// Your own form cues, shown before a set.
    public var cues: String = ""
    public var isCustom: Bool = false
    public var createdAt: Date = Date()
    /// Built-ins only: a stable key such as "bench-press", so two devices that each seeded the
    /// library can be merged into one (#66).
    public var seedKey: String?
    /// The unit `barWeight` and `stackStep` are in. Nil means lb (everything before #65).
    public var unitRaw: String?

    // Deleting an exercise from the library never erases logged history (#66).
    @Relationship(deleteRule: .nullify, inverse: \WorkoutExercise.exercise)
    public var workoutExercises: [WorkoutExercise]? = []
    @Relationship(deleteRule: .cascade, inverse: \RoutineExercise.exercise)
    public var routineItems: [RoutineExercise]? = []
    @Relationship(deleteRule: .nullify, inverse: \PersonalRecord.exercise)
    public var records: [PersonalRecord]? = []

    public init(name: String, equipment: Equipment, primary: [String], secondary: [String] = [],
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
        self.unitRaw = Units.current.rawValue
    }

    public var equipment: Equipment {
        get { Equipment(rawValue: equipmentRaw) ?? .other }
        set { equipmentRaw = newValue.rawValue }
    }

    public var tracking: Tracking {
        get { Tracking(rawValue: trackingRaw) ?? .reps }
        set { trackingRaw = newValue.rawValue }
    }

    public var usesPlates: Bool { (equipment == .barbell && barWeight > 0) || (equipment == .machine && plateLoaded) }
    public var usesHandWeights: Bool { equipment.isHandWeight }
    /// A pin-selected weight stack: cables, and machines not loaded with plates.
    public var usesStack: Bool { equipment == .cable || (equipment == .machine && !plateLoaded) }
    public var stackIncrement: Double { stackStep > 0 ? stackStep : Units.current.stackStep }

    /// How many of the logged weight you lift at once. Weight for dumbbells and kettlebells is per
    /// bell, so a pair counts twice toward volume.
    public var bells: Int { usesHandWeights && !singleBell ? 2 : 1 }

    /// "Dumbbell", "Single dumbbell", "Kettlebells"… for lists.
    public var equipmentLabel: String {
        guard usesHandWeights else { return equipment.label }
        return singleBell ? "Single \(equipment.rawValue)" : "\(equipment.label) pair"
    }

    public var primaryMuscle: String { primaryMuscles.first ?? "Other" }

    /// Finished sessions of this exercise, newest first.
    public var finishedSessions: [WorkoutExercise] {
        (workoutExercises ?? [])
            .filter { $0.workout?.endedAt != nil }
            .sorted { ($0.workout?.startedAt ?? .distantPast) > ($1.workout?.startedAt ?? .distantPast) }
    }

    public func best(_ kind: PRKind) -> PersonalRecord? {
        (records ?? []).filter { $0.kind == kind }.max { $0.value < $1.value }
    }
}

@Model
public final class Routine {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var name: String = ""
    public var createdAt: Date = Date()
    public var notes: String = ""
    @Relationship(deleteRule: .cascade, inverse: \RoutineExercise.routine)
    public var items: [RoutineExercise]? = []
    @Relationship(deleteRule: .nullify, inverse: \Workout.routine)
    public var workouts: [Workout]? = []
    @Relationship(deleteRule: .nullify, inverse: \ProgramSlot.routine)
    public var programSlots: [ProgramSlot]? = []

    public init(name: String) { self.name = name }

    public var orderedItems: [RoutineExercise] { (items ?? []).sorted { $0.order < $1.order } }

    public var lastPerformed: Date? {
        (workouts ?? []).compactMap(\.endedAt).max()
    }
}

@Model
public final class RoutineExercise {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var routine: Routine?
    public var exercise: Exercise?
    public var order: Int = 0
    public var targetSets: Int = 3
    public var repLow: Int = 8
    public var repHigh: Int = 10
    public var targetRPE: Double?
    public var restSeconds: Int = 120
    /// Items sharing a group number are a superset.
    public var supersetGroup: Int?

    public init(exercise: Exercise, order: Int) {
        self.exercise = exercise
        self.order = order
        self.restSeconds = exercise.defaultRestSeconds
    }

    public var repRangeLabel: String { repLow == repHigh ? "\(repLow)" : "\(repLow)–\(repHigh)" }
}

@Model
public final class Workout {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var name: String = "Workout"
    public var startedAt: Date = Date()
    public var endedAt: Date?
    public var notes: String = ""
    public var routine: Routine?
    /// The program version this workout was started from, if any.
    public var programVersion: ProgramVersion?
    /// The slot's `order` in that version, or -1.
    public var programSlot: Int = -1
    /// Ticked off its slot. False for a workout ended early and kept pending.
    public var countsForProgram: Bool = false
    /// The unit this workout's weights and distances are in. Nil means lb (everything before #65).
    public var unitRaw: String?
    /// Which device runs this workout while it's open (#26). Nil: the phone (or the device that
    /// made it). "watch": started on the watch, which owns it until the phone takes over.
    /// "handedOff": the watch's own copy after the phone took over; a duplicate to drop.
    public var runningOn: String?
    @Relationship(deleteRule: .cascade, inverse: \WorkoutExercise.workout)
    public var exercises: [WorkoutExercise]? = []

    public init(name: String, routine: Routine? = nil) {
        self.name = name
        self.routine = routine
        self.startedAt = Date()
        self.unitRaw = Units.current.rawValue
    }

    public var ordered: [WorkoutExercise] { (exercises ?? []).sorted { $0.order < $1.order } }

    public var completedSets: [SetEntry] { ordered.flatMap { $0.completedSets } }

    public var volume: Double { completedSets.reduce(0) { $0 + $1.volume } }

    public var duration: TimeInterval { (endedAt ?? Date()).timeIntervalSince(startedAt) }

    public var prs: [PersonalRecord] {
        ordered.flatMap { $0.orderedSets.flatMap { $0.records ?? [] } }
    }
}

@Model
public final class WorkoutExercise {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var workout: Workout?
    public var exercise: Exercise?
    public var order: Int = 0
    public var supersetGroup: Int?
    public var restSeconds: Int = 120
    public var repLow: Int?
    public var repHigh: Int?
    public var targetRPE: Double?
    public var notes: String = ""
    /// What the exercise was when this was logged, so editing the exercise later doesn't rewrite
    /// history (#72). Empty, 0 and nil mean "not recorded" (rows from before), read live instead.
    public var exerciseName: String = ""
    public var bellsAtLog: Int = 0
    public var trackingAtLog: String?
    @Relationship(deleteRule: .cascade, inverse: \SetEntry.workoutExercise)
    public var sets: [SetEntry]? = []

    public init(exercise: Exercise, order: Int) {
        self.exercise = exercise
        self.order = order
        self.restSeconds = exercise.defaultRestSeconds
        snapshotExercise()
    }

    /// Copies the exercise's name, bell count and tracking. Done when it's added and again when
    /// the workout is saved; after that, history reads these.
    public func snapshotExercise() {
        guard let e = exercise else { return }
        exerciseName = e.name
        bellsAtLog = e.bells
        trackingAtLog = e.trackingRaw
    }

    /// A finished workout reads its snapshot; one in progress follows the live exercise.
    private var frozen: Bool { workout?.endedAt != nil || exercise == nil }

    public var name: String {
        if frozen, !exerciseName.isEmpty { return exerciseName }
        return exercise?.name ?? (exerciseName.isEmpty ? "Exercise" : exerciseName)
    }
    /// How many of the logged weight were lifted at once (2 for a dumbbell pair).
    public var bells: Int {
        if frozen, bellsAtLog > 0 { return bellsAtLog }
        return exercise?.bells ?? max(bellsAtLog, 1)
    }
    public var tracking: Tracking {
        if frozen, let t = trackingAtLog.flatMap(Tracking.init(rawValue:)) { return t }
        return exercise?.tracking ?? trackingAtLog.flatMap(Tracking.init(rawValue:)) ?? .reps
    }
    public var orderedSets: [SetEntry] { (sets ?? []).sorted { $0.index < $1.index } }
    public var completedSets: [SetEntry] { orderedSets.filter(\.isCompleted) }
    /// Sets as a lifter counts them: a left + right pair is one set, counted when the right is ticked.
    public var completedSetCount: Int { completedSets.filter { $0.isSetMarker && $0.kind.counts }.count }

    /// The other side of a left/right pair.
    public func partner(of set: SetEntry) -> SetEntry? {
        guard let side = set.side else { return nil }
        let sets = orderedSets
        guard let i = sets.firstIndex(where: { $0 === set }) else { return nil }
        let j = side == .left ? i + 1 : i - 1
        guard sets.indices.contains(j), sets[j].side != nil, sets[j].side != side else { return nil }
        return sets[j]
    }
    public var nextOpenSet: SetEntry? { orderedSets.first { !$0.isCompleted } }
    public var isDone: Bool { !orderedSets.isEmpty && orderedSets.allSatisfy(\.isCompleted) }

    public var targetLabel: String? {
        guard tracking != .distance, let lo = repLow, let hi = repHigh else { return nil }
        var s = lo == hi ? "\(lo) reps" : "\(lo)–\(hi) reps"
        if let r = targetRPE { s += " @ \(RPE.format(r))" }
        return s
    }

    /// The same exercise in the most recent finished workout (not this one).
    public var previousSession: WorkoutExercise? {
        exercise?.finishedSessions.first { $0.workout !== workout }
    }

    /// Working-set number (warmups not counted), 1-based, for display.
    public func workingNumber(of set: SetEntry) -> Int? {
        guard set.kind != .warmup else { return nil }
        // Left and right rows share a number.
        let working = orderedSets.filter { $0.kind != .warmup && $0.side == set.side }
        return (working.firstIndex { $0 === set } ?? 0) + 1
    }
}

@Model
public final class SetEntry {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var workoutExercise: WorkoutExercise?
    public var index: Int = 0
    public var kindRaw: String = SetKind.working.rawValue
    /// "L" or "R" for unilateral exercises, nil otherwise.
    public var sideRaw: String?
    public var weight: Double = 0
    public var reps: Int = 0
    /// Carries: in yards (lb) or meters (kg), like weight follows the unit setting.
    public var distance: Double = 0
    public var rpe: Double?
    /// Non-nil means ticked. This timestamp is the event that drives the right pane.
    public var completedAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \PersonalRecord.setEntry)
    public var records: [PersonalRecord]? = []

    public init(index: Int, kind: SetKind = .working, weight: Double = 0, reps: Int = 0, rpe: Double? = nil,
         distance: Double = 0) {
        self.index = index
        self.kindRaw = kind.rawValue
        self.weight = weight
        self.reps = reps
        self.rpe = rpe
        self.distance = distance
    }

    public var kind: SetKind {
        get { SetKind(rawValue: kindRaw) ?? .working }
        set { kindRaw = newValue.rawValue }
    }
    public var isCompleted: Bool { completedAt != nil }
    public var side: Side? {
        get { sideRaw.flatMap(Side.init(rawValue:)) }
        set { sideRaw = newValue?.rawValue }
    }
    /// Counts as one set: every unsided row, and the right row of a pair.
    public var isSetMarker: Bool { side != .left }
    /// " · left" for unilateral rows.
    public var sideSuffix: String { side.map { " · \($0.word)" } ?? "" }
    public var isDistance: Bool { workoutExercise?.tracking == .distance }
    /// Distance sets have no rep max.
    public var e1RM: Double { isDistance ? 0 : Lift.e1RM(weight: weight, reps: reps, rpe: rpe) }
    /// Weight × reps (× both bells for a pair). Carries and warmups don't count.
    public var volume: Double {
        guard kind.counts, !isDistance else { return 0 }
        return weight * Double(reps) * Double(workoutExercise?.bells ?? 1)
    }
    /// "225 × 5", or "70 × 40 yd" for a carry.
    public var label: String {
        isDistance ? "\(Units.format(weight)) × \(Units.format(distance)) \(Units.distanceSymbol)"
                   : "\(Units.format(weight)) × \(reps)"
    }
    /// With the weight unit: "225 lb × 5", "70 lb × 40 yd".
    public var fullLabel: String {
        isDistance ? "\(Units.format(weight)) \(Units.symbol) × \(Units.format(distance)) \(Units.distanceSymbol)"
                   : "\(Units.format(weight)) \(Units.symbol) × \(reps)"
    }
    /// Reps or distance, whichever this exercise measures.
    public var amount: Double {
        get { isDistance ? distance : Double(reps) }
        set { if isDistance { distance = newValue } else { reps = Int(newValue) } }
    }
    public var hasAmount: Bool { amount > 0 }
    /// For picking a session's best set: e1RM, or load × distance for a carry.
    public var score: Double { isDistance ? weight * max(distance, 1) : e1RM }
    public func value(for kind: PRKind) -> Double {
        switch kind {
        case .e1RM: e1RM
        case .weight: weight
        case .distance: isDistance ? distance : 0
        }
    }
}

@Model
public final class PersonalRecord {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var exercise: Exercise?
    public var setEntry: SetEntry?
    public var kindRaw: String = PRKind.e1RM.rawValue
    public var value: Double = 0
    public var weight: Double = 0
    public var reps: Int = 0
    public var achievedAt: Date = Date()
    /// The unit `value` and `weight` are in. Nil means lb (everything before #65).
    public var unitRaw: String?

    public init(exercise: Exercise, set: SetEntry, kind: PRKind, value: Double) {
        self.exercise = exercise
        self.setEntry = set
        self.kindRaw = kind.rawValue
        self.value = value
        self.weight = set.weight
        self.reps = set.reps
        self.achievedAt = set.completedAt ?? Date()
        self.unitRaw = set.workoutExercise?.workout?.unitRaw ?? Units.current.rawValue
    }

    public var kind: PRKind { PRKind(rawValue: kindRaw) ?? .e1RM }
    /// "315 lb", "80 yd".
    public var valueText: String { "\(Units.format(kind == .e1RM ? value.rounded() : value)) \(kind.unit)" }
}
