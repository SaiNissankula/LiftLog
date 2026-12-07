import Foundation
import SwiftData

/// A workout started on the watch, copied to the phone when the phone takes over (#26).
///
/// iCloud gets the watch's copy to the phone eventually, but can take minutes. So the watch sends
/// this over WatchConnectivity and the phone builds the same workout from it, with the same uids.
/// The phone's copy is always a new record with the same uid; when iCloud delivers the watch's
/// own copy (marked "watch" or "handedOff"), `dropHandedOffCopies` deletes it. Never adopting the
/// watch's record means the watch's last writes to it can't land on the phone's live workout.
public nonisolated struct WatchWorkoutSnapshot: Codable, Equatable, Sendable {
    public struct SetRow: Codable, Equatable, Sendable {
        public var uid: String
        public var index: Int
        public var kindRaw: String
        public var sideRaw: String?
        public var weight: Double
        public var reps: Int
        public var distance: Double
        public var rpe: Double?
        public var completedAt: Date?
    }

    public struct ExerciseRow: Codable, Equatable, Sendable {
        public var uid: String
        public var exerciseUID: String
        public var exerciseName: String
        public var order: Int
        public var supersetGroup: Int?
        public var restSeconds: Int
        public var repLow: Int?
        public var repHigh: Int?
        public var targetRPE: Double?
        public var notes: String
        public var sets: [SetRow]
    }

    public var uid: String
    public var name: String
    public var startedAt: Date
    public var notes: String
    public var unitRaw: String?
    public var routineUID: String?
    public var programVersionUID: String?
    public var programSlot: Int
    public var exercises: [ExerciseRow]
    /// The rest the watch was running, so the phone carries on with it.
    public var restStartedAt: Date?
    public var restEndsAt: Date?

    @MainActor public init(_ w: Workout, restStartedAt: Date? = nil, restEndsAt: Date? = nil) {
        uid = w.uid
        name = w.name
        startedAt = w.startedAt
        notes = w.notes
        unitRaw = w.unitRaw
        routineUID = w.routine?.uid
        programVersionUID = w.programVersion?.uid
        programSlot = w.programSlot
        self.restStartedAt = restStartedAt
        self.restEndsAt = restEndsAt
        exercises = w.ordered.map { we in
            ExerciseRow(uid: we.uid, exerciseUID: we.exercise?.uid ?? "", exerciseName: we.name, order: we.order,
                        supersetGroup: we.supersetGroup, restSeconds: we.restSeconds, repLow: we.repLow,
                        repHigh: we.repHigh, targetRPE: we.targetRPE, notes: we.notes,
                        sets: we.orderedSets.map { s in
                            SetRow(uid: s.uid, index: s.index, kindRaw: s.kindRaw, sideRaw: s.sideRaw,
                                   weight: s.weight, reps: s.reps, distance: s.distance, rpe: s.rpe,
                                   completedAt: s.completedAt)
                        })
        }
    }

    public func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return ["takeover": data]
    }

    public static func decode(_ dict: [String: Any]) -> WatchWorkoutSnapshot? {
        guard let data = dict["takeover"] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchWorkoutSnapshot.self, from: data)
    }

    /// Builds (or updates) this workout in the phone's store, owned by the phone. Rows that iCloud
    /// already brought over are updated in place, matched by uid; the watch's values win, since it
    /// ran the workout until now. Exercises are matched by uid, then by name. Returns the workout.
    @discardableResult
    @MainActor public func apply(to context: ModelContext) -> Workout {
        func fetch<T: PersistentModel>(_ d: FetchDescriptor<T>) -> T? { (try? context.fetch(d))?.first }
        let wuid = uid
        // Only the phone's own copy, from an earlier takeover message, is reused.
        let w = fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.uid == wuid && $0.runningOn == nil }))
            ?? {
                let w = Workout(name: name)
                w.uid = uid
                context.insert(w)
                return w
            }()
        w.name = name
        w.startedAt = startedAt
        w.notes = notes
        w.unitRaw = unitRaw
        w.runningOn = nil
        w.endedAt = nil
        if let r = routineUID { w.routine = fetch(FetchDescriptor<Routine>(predicate: #Predicate { $0.uid == r })) }
        if let v = programVersionUID {
            w.programVersion = fetch(FetchDescriptor<ProgramVersion>(predicate: #Predicate { $0.uid == v }))
        }
        w.programSlot = programSlot

        let library = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        for row in exercises {
            let euid = row.exerciseUID
            let ex = library.first { $0.uid == euid } ?? library.first { $0.name == row.exerciseName }
            let we: WorkoutExercise
            if let existing = (w.exercises ?? []).first(where: { $0.uid == row.uid }) {
                we = existing
                if let ex { we.exercise = ex }
            } else if let ex {
                we = WorkoutExercise(exercise: ex, order: row.order)
                we.uid = row.uid
                we.workout = w
                context.insert(we)
            } else {
                // The exercise isn't on the phone yet (made on the watch, not synced): skip it
                // rather than invent a library entry. Its sets stay in the watch's copy in iCloud.
                continue
            }
            we.order = row.order
            we.supersetGroup = row.supersetGroup
            we.restSeconds = row.restSeconds
            we.repLow = row.repLow
            we.repHigh = row.repHigh
            we.targetRPE = row.targetRPE
            we.notes = row.notes
            for sr in row.sets {
                let s: SetEntry
                if let existing = (we.sets ?? []).first(where: { $0.uid == sr.uid }) {
                    s = existing
                } else {
                    s = SetEntry(index: sr.index)
                    s.uid = sr.uid
                    s.workoutExercise = we
                    context.insert(s)
                }
                s.index = sr.index
                s.kindRaw = sr.kindRaw
                s.sideRaw = sr.sideRaw
                s.weight = sr.weight
                s.reps = sr.reps
                s.distance = sr.distance
                s.rpe = sr.rpe
                s.completedAt = sr.completedAt
            }
            // Sets deleted on the watch.
            let keep = Set(row.sets.map(\.uid))
            for s in we.sets ?? [] where !keep.contains(s.uid) { context.delete(s) }
        }
        // Personal records are rebuilt on the phone from what was ticked.
        for we in w.ordered {
            for s in we.completedSets { WorkoutEngine.recordPRs(for: s, in: context) }
        }
        return w
    }
}

/// What the phone shows in its "running on watch" bar, sent by the watch while it owns a workout.
public nonisolated struct WatchWorkoutStatus: Codable, Equatable, Sendable {
    public var uid: String
    public var name: String
    public var startedAt: Date
    public var setsDone: Int

    public init(uid: String, name: String, startedAt: Date, setsDone: Int) {
        self.uid = uid
        self.name = name
        self.startedAt = startedAt
        self.setsDone = setsDone
    }
}

public extension StoreMaintenance {
    /// After a takeover the phone has its own copy of the workout (`runningOn` nil), so the
    /// watch's copy with the same uid, marked "watch" or "handedOff", is a duplicate once iCloud
    /// brings it over. Deletes it (#26). A watch copy with no phone copy is left alone: it's a
    /// workout still running on the watch, or its data isn't anywhere else yet.
    static func dropHandedOffCopies(_ context: ModelContext) {
        let watchCopies = (try? context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.runningOn != nil }))) ?? []
        for w in watchCopies {
            let id = w.uid
            let kept = (try? context.fetchCount(FetchDescriptor<Workout>(
                predicate: #Predicate { $0.uid == id && $0.runningOn == nil }))) ?? 0
            if kept > 0 { context.delete(w) }
        }
    }
}
