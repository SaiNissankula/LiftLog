import Foundation
import SwiftData

/// What the App Clip leaves for the full app (#97): the routine it ran, packed like a share, and
/// the workout logged with it. Written as JSON to the shared app group; the full app imports it
/// once on launch and then deletes it.
public nonisolated struct ClipHandoff: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    /// The routine's id in the full app, so a second import finds it instead of copying it.
    public var routineUID: String
    /// One routine, one slot (`SharedProgram(routine:)`).
    public var routine: SharedProgram
    /// Nil when the clip ran out before a workout was saved: the routine still comes over.
    public var workout: LoggedWorkout?

    public init(version: Int = ClipHandoff.currentVersion, routineUID: String = UUID().uuidString,
                routine: SharedProgram, workout: LoggedWorkout? = nil) {
        self.version = version
        self.routineUID = routineUID
        self.routine = routine
        self.workout = workout
    }

    public nonisolated struct LoggedWorkout: Codable, Equatable, Sendable {
        /// Becomes the full app's `Workout.uid`, so importing twice never makes two workouts.
        public var uid: String
        public var name: String
        public var startedAt: Date
        public var endedAt: Date
        /// "lb" or "kg": the unit the weights were logged in.
        public var unit: String
        public var exercises: [LoggedExercise]

        public init(uid: String, name: String, startedAt: Date, endedAt: Date, unit: String,
                    exercises: [LoggedExercise]) {
            self.uid = uid
            self.name = name
            self.startedAt = startedAt
            self.endedAt = endedAt
            self.unit = unit
            self.exercises = exercises
        }
    }

    public nonisolated struct LoggedExercise: Codable, Equatable, Sendable {
        /// Index into `routine.exercises`.
        public var exercise: Int
        public var order: Int
        public var restSeconds: Int
        public var superset: Int?
        public var repLow: Int?
        public var repHigh: Int?
        public var targetRPE: Double?
        public var sets: [LoggedSet]

        public init(exercise: Int, order: Int, restSeconds: Int, superset: Int? = nil, repLow: Int? = nil,
                    repHigh: Int? = nil, targetRPE: Double? = nil, sets: [LoggedSet]) {
            self.exercise = exercise
            self.order = order
            self.restSeconds = restSeconds
            self.superset = superset
            self.repLow = repLow
            self.repHigh = repHigh
            self.targetRPE = targetRPE
            self.sets = sets
        }
    }

    public nonisolated struct LoggedSet: Codable, Equatable, Sendable {
        public var index: Int
        public var kind: SetKind
        public var side: Side?
        public var weight: Double
        public var reps: Int
        public var distance: Double
        public var rpe: Double?
        public var completedAt: Date

        public init(index: Int, kind: SetKind = .working, side: Side? = nil, weight: Double, reps: Int,
                    distance: Double = 0, rpe: Double? = nil, completedAt: Date) {
            self.index = index
            self.kind = kind
            self.side = side
            self.weight = weight
            self.reps = reps
            self.distance = distance
            self.rpe = rpe
            self.completedAt = completedAt
        }
    }

    public nonisolated enum HandoffError: Error, Equatable, Sendable {
        case newerVersion(Int)
        case unreadable
    }
}

// MARK: - Building (App Clip side)

public extension ClipHandoff.LoggedWorkout {
    /// A saved workout, its exercises mapped to indices of the shared routine. Only ticked sets
    /// travel; an exercise the routine doesn't know (the clip can't add one) is left out.
    init(workout w: Workout, exerciseIndex: (Exercise) -> Int?) {
        let exercises: [ClipHandoff.LoggedExercise] = w.ordered.compactMap { we in
            guard let ex = we.exercise, let idx = exerciseIndex(ex) else { return nil }
            let sets = we.orderedSets.compactMap { s -> ClipHandoff.LoggedSet? in
                guard let done = s.completedAt else { return nil }
                return ClipHandoff.LoggedSet(index: s.index, kind: s.kind, side: s.side, weight: s.weight,
                                             reps: s.reps, distance: s.distance, rpe: s.rpe, completedAt: done)
            }
            guard !sets.isEmpty else { return nil }
            return ClipHandoff.LoggedExercise(exercise: idx, order: we.order, restSeconds: we.restSeconds,
                                              superset: we.supersetGroup, repLow: we.repLow, repHigh: we.repHigh,
                                              targetRPE: we.targetRPE, sets: sets)
        }
        self.init(uid: w.uid, name: w.name, startedAt: w.startedAt, endedAt: w.endedAt ?? Date(),
                  unit: w.unitRaw ?? Units.current.rawValue, exercises: exercises)
    }
}

// MARK: - Importing (full app side)

public struct ClipImportResult {
    public let routine: Routine
    /// Nil when the handoff had no workout, or that workout was already imported.
    public let workout: Workout?
}

public extension ClipHandoff {
    /// Brings the routine and workout into `context`. Safe to run twice: the routine is found by
    /// `routineUID` and the workout by its uid, so a second run adds nothing. Exercises are matched
    /// like a shared program (#60: uid, then seedKey, then name + equipment).
    @discardableResult
    func importInto(_ context: ModelContext) throws -> ClipImportResult {
        if version > Self.currentVersion { throw HandoffError.newerVersion(version) }
        guard version >= 1, let valid = try? routine.validated(), let rIdx = valid.slots.first?.routine else {
            throw HandoffError.unreadable
        }
        let routineUID = self.routineUID
        var used = Set(valid.routines[rIdx].items.map(\.exercise))
        for e in workout?.exercises ?? [] where valid.exercises.indices.contains(e.exercise) {
            used.insert(e.exercise)
        }

        let existing = try context.fetch(FetchDescriptor<Routine>(predicate: #Predicate { $0.uid == routineUID })).first
        let routine: Routine
        let exercises: [Int: Exercise]
        if let existing {
            routine = existing
            exercises = valid.resolveExercises(used, in: context).exercises
        } else {
            let made = try valid.importRoutine(at: rIdx, into: context)
            routine = made.routine
            routine.uid = routineUID
            var all = made.exercises
            let rest = used.subtracting(all.keys)
            if !rest.isEmpty {
                all.merge(valid.resolveExercises(rest, in: context).exercises) { a, _ in a }
            }
            exercises = all
        }

        var imported: Workout?
        if let logged = workout {
            let wid = logged.uid
            let already = try context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.uid == wid })).first
            if already == nil {
                imported = logged.insert(into: context, routine: routine, exercises: exercises)
            }
        }
        context.saveOrReport("the App Clip workout")
        return ClipImportResult(routine: routine, workout: imported)
    }
}

private extension ClipHandoff.LoggedWorkout {
    func insert(into context: ModelContext, routine: Routine, exercises: [Int: Exercise]) -> Workout {
        let w = Workout(name: name, routine: routine)
        w.uid = uid
        w.startedAt = startedAt
        w.endedAt = endedAt
        w.unitRaw = WeightUnit(rawValue: unit)?.rawValue ?? WeightUnit.lb.rawValue
        context.insert(w)
        for logged in self.exercises {
            guard let ex = exercises[logged.exercise] else { continue }
            let we = WorkoutExercise(exercise: ex, order: logged.order)
            we.restSeconds = logged.restSeconds
            we.supersetGroup = logged.superset
            we.repLow = logged.repLow
            we.repHigh = logged.repHigh
            we.targetRPE = logged.targetRPE
            we.workout = w
            context.insert(we)
            for ls in logged.sets {
                let s = SetEntry(index: ls.index, kind: ls.kind, weight: ls.weight, reps: ls.reps, rpe: ls.rpe,
                                 distance: ls.distance)
                s.side = ls.side
                s.completedAt = ls.completedAt
                s.workoutExercise = we
                context.insert(s)
            }
            we.snapshotExercise()
        }
        return w
    }
}

// MARK: - App group file

/// The handoff file in `group.com.sainissankula.liftlog`. A list, so two clip workouts before
/// installing both come over. Unsigned simulator builds have no group container and use the
/// group's `UserDefaults` instead, like `ProgramSnapshotStore`.
public nonisolated enum ClipHandoffStore {
    static let filename = "clip-handoff.json"
    private static let defaultsKey = "clipHandoff.v1"

    private static func fileURL(directory: URL?) -> URL? {
        if let directory { return directory.appendingPathComponent(filename) }
        #if targetEnvironment(simulator)
        return nil
        #else
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedProgram.appGroup)?
            .appendingPathComponent(filename)
        #endif
    }

    private static var defaults: UserDefaults { UserDefaults(suiteName: SharedProgram.appGroup) ?? .standard }

    public static func load(directory: URL? = nil) -> [ClipHandoff] {
        let data: Data? = if let url = fileURL(directory: directory) {
            try? Data(contentsOf: url)
        } else {
            defaults.data(forKey: defaultsKey)
        }
        guard let data else { return [] }
        return (try? JSONDecoder().decode([ClipHandoff].self, from: data)) ?? []
    }

    /// Adds `handoff`. The clip saves the routine alone when a workout starts, then again with the
    /// workout: that replaces the routine-only entry. Two workouts of one routine both stay.
    public static func save(_ handoff: ClipHandoff, directory: URL? = nil) {
        var list = load(directory: directory)
        let sameRoutine = { (h: ClipHandoff) in h.routineUID == handoff.routineUID }
        if handoff.workout == nil, list.contains(where: sameRoutine) { return }
        list.removeAll { sameRoutine($0) && ($0.workout == nil || $0.workout?.uid == handoff.workout?.uid) }
        list.append(handoff)
        write(list, directory: directory)
    }

    public static func clear(directory: URL? = nil) {
        write([], directory: directory)
    }

    private static func write(_ list: [ClipHandoff], directory: URL?) {
        let url = fileURL(directory: directory)
        if list.isEmpty {
            if let url { try? FileManager.default.removeItem(at: url) } else { defaults.removeObject(forKey: defaultsKey) }
            return
        }
        guard let data = try? JSONEncoder().encode(list) else { return }
        if let url { try? data.write(to: url, options: .atomic) } else { defaults.set(data, forKey: defaultsKey) }
    }

    /// Imports every waiting handoff into `context`, then deletes the file. A handoff that can't
    /// be read is dropped rather than retried forever. Returns what came in, newest last.
    @MainActor
    @discardableResult
    public static func importAll(into context: ModelContext, directory: URL? = nil) -> [ClipImportResult] {
        let list = load(directory: directory)
        guard !list.isEmpty else { return [] }
        let results = list.compactMap { try? $0.importInto(context) }
        clear(directory: directory)
        return results
    }
}
