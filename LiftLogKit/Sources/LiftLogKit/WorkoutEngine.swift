import Foundation
import SwiftData

/// The rules that decide what a workout is: starting from a routine, filling sets from last time,
/// where a tick leads, personal records and what saving keeps (#69). No UI, timers or haptics, so
/// the iPhone, the App Clip and the standalone watch (#26) all run the same rules.
public enum WorkoutEngine {
    // MARK: Start

    /// A new workout from `routine`, inserted into `context`. From a program slot it counts for that
    /// slot; from anywhere else only when the routine is the program's next up (#43, decision 1).
    @discardableResult
    public static func start(routine: Routine, slot: ProgramSlot? = nil, in context: ModelContext) -> Workout {
        let w = Workout(name: routine.name, routine: routine)
        context.insert(w)
        if let program = Program.active(in: context) {
            program.rollOver()
            let next = program.nextWorkout
            if let target = slot ?? (next?.routine === routine ? next : nil),
               target.routine === routine, target.version === program.currentVersion {
                w.programVersion = target.version
                w.programSlot = target.order
            }
        }
        for item in routine.orderedItems {
            guard let ex = item.exercise else { continue }
            let we = WorkoutExercise(exercise: ex, order: item.order)
            we.restSeconds = item.restSeconds
            we.supersetGroup = item.supersetGroup
            we.repLow = item.repLow
            we.repHigh = item.repHigh
            we.targetRPE = item.targetRPE
            we.workout = w
            context.insert(we)
            fillSets(we, count: max(item.targetSets, 1), defaultReps: item.repHigh, in: context)
        }
        return w
    }

    /// The active program's next workout, when it has exercises.
    public static func upNextSlot(in context: ModelContext) -> ProgramSlot? {
        guard let slot = Program.active(in: context)?.nextWorkout,
              !(slot.routine?.orderedItems.isEmpty ?? true) else { return nil }
        return slot
    }

    /// With a program: its next workout. Without one, routines run in rotation: the one after the
    /// routine you did last, in the order the home screen lists them. The first routine if you
    /// haven't done any yet; nil if none have exercises.
    public static func upNextRoutine(in context: ModelContext) -> Routine? {
        if let routine = upNextSlot(in: context)?.routine { return routine }
        let all = (try? context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        let usable = all.filter { !$0.orderedItems.isEmpty }
        guard let last = usable.filter({ $0.lastPerformed != nil })
                .max(by: { $0.lastPerformed! < $1.lastPerformed! }),
              let i = usable.firstIndex(where: { $0 === last }) else { return usable.first }
        return usable[(i + 1) % usable.count]
    }

    /// Adds exercises at the end, with as many sets as last time (at least 3). Returns the first added.
    @discardableResult
    public static func add(_ exercises: [Exercise], to w: Workout, in context: ModelContext) -> WorkoutExercise? {
        var order = (w.ordered.last?.order ?? -1) + 1
        var firstAdded: WorkoutExercise?
        for ex in exercises {
            let we = WorkoutExercise(exercise: ex, order: order)
            we.workout = w
            context.insert(we)
            let prev = we.previousSession?.orderedSets.filter { $0.kind != .warmup && $0.isSetMarker } ?? []
            fillSets(we, count: max(prev.count, 3), defaultReps: 0, in: context)
            order += 1
            if firstAdded == nil { firstAdded = we }
        }
        return firstAdded
    }

    // MARK: Sets

    /// Last session's sets for one side: left rows (or unsided) for the left, right rows (or unsided) otherwise.
    static func pool(_ sets: [SetEntry], for side: Side?) -> [SetEntry] {
        side == .left ? sets.filter { $0.side != .right } : sets.filter { $0.side != .left }
    }

    static func sides(_ we: WorkoutExercise) -> [Side?] {
        we.exercise?.unilateral == true ? [.left, .right] : [nil]
    }

    /// New sets for an exercise, copied from last time. Unilateral exercises get a left and a right row per set.
    public static func fillSets(_ we: WorkoutExercise, count: Int, defaultReps: Int, in context: ModelContext) {
        let prev = we.previousSession?.orderedSets.filter { $0.kind != .warmup } ?? []
        let carry = we.exercise?.tracking == .distance
        var idx = 0
        for i in 0..<count {
            for side in sides(we) {
                let from = pool(prev, for: side)
                let p = i < from.count ? from[i] : from.last
                let s = SetEntry(index: idx, kind: .working, weight: p?.weight ?? 0,
                                 reps: carry ? 0 : p?.reps ?? defaultReps, rpe: nil, distance: p?.distance ?? 0)
                s.side = side
                s.workoutExercise = we
                context.insert(s)
                idx += 1
            }
        }
    }

    /// One more set (a left and right pair for unilateral exercises), copied from the set above or
    /// from last time. Returns the first row added.
    @discardableResult
    public static func addSet(to we: WorkoutExercise, kind: SetKind = .working, in context: ModelContext) -> SetEntry {
        let sets = we.orderedSets
        var idx = (sets.last?.index ?? -1) + 1
        let prevSets = we.previousSession?.orderedSets.filter { $0.kind != .warmup } ?? []
        let workingIdx = sets.filter { $0.kind != .warmup && $0.isSetMarker }.count
        var first: SetEntry?
        for side in sides(we) {
            let from = pool(prevSets, for: side)
            let source = pool(sets, for: side).last ?? (workingIdx < from.count ? from[workingIdx] : nil)
            let s = SetEntry(index: idx, kind: kind, weight: source?.weight ?? 0, reps: source?.reps ?? 0, rpe: nil,
                             distance: source?.distance ?? 0)
            s.side = side
            s.workoutExercise = we
            context.insert(s)
            idx += 1
            if first == nil { first = s }
        }
        return first!
    }

    /// Barbell, dumbbell and machine sets can't be ticked at 0.
    public static func requiresWeight(_ set: SetEntry) -> Bool {
        guard !set.isDistance, let equipment = set.workoutExercise?.exercise?.equipment else { return false }
        return [.barbell, .dumbbell, .machine].contains(equipment)
    }

    /// The set a Tick button logs: the current exercise's next open set, else the first open one.
    public static func tickTarget(in w: Workout?, current: WorkoutExercise?) -> SetEntry? {
        if let s = current?.nextOpenSet { return s }
        return w?.ordered.lazy.compactMap(\.nextOpenSet).first
    }

    // MARK: Ticking

    /// Where a tick leads. The caller turns it into a pane, a rest timer and haptics.
    public enum TickStep: Equatable {
        /// The other side of a left/right pair is still open: stay, with the short side rest (0 = none).
        case switchSides(WorkoutExercise, restSeconds: Int)
        /// Mid superset round: go straight to the next exercise of the group, no rest.
        case supersetNext(WorkoutExercise)
        /// More sets here (or the round restarts): rest, then this exercise.
        case rest(WorkoutExercise, seconds: Int)
        /// The exercise (or superset round) is done. `next` is the next one with open sets.
        case exerciseDone(finished: WorkoutExercise, next: WorkoutExercise?, restSeconds: Int)
    }

    /// Marks `set` done, carries the amount from the set above if it has none, and says where the
    /// workout goes next. Nil if the set can't be ticked (already done, or a required weight is 0).
    public static func tick(_ set: SetEntry, now: Date = Date()) -> TickStep? {
        guard let we = set.workoutExercise, !set.isCompleted else { return nil }
        guard !requiresWeight(set) || set.weight > 0 else { return nil }
        set.completedAt = now
        if !set.hasAmount, let prev = we.orderedSets.last(where: { $0.isCompleted && $0 !== set }) {
            set.amount = prev.amount
        }
        return step(after: set, in: we)
    }

    /// Where the workout goes after `set` (already ticked) in `we`.
    public static func step(after set: SetEntry, in we: WorkoutExercise) -> TickStep {
        // Either side can be logged first. Stay on this exercise until its partner is done.
        if let partner = we.partner(of: set), !partner.isCompleted {
            return .switchSides(we, restSeconds: we.exercise?.sideRestSeconds ?? 0)
        }
        // Supersets alternate: after A, go straight to B; rest only after the round.
        let group = supersetMembers(of: we)
        if group.count > 1 {
            let idx = group.firstIndex { $0 === we } ?? 0
            if let partner = Array(group[(idx + 1)...]).first(where: { $0.nextOpenSet != nil }) {
                return .supersetNext(partner)
            }
            if let restart = group.first(where: { $0.nextOpenSet != nil }) {
                return .rest(restart, seconds: we.restSeconds)
            }
        } else if we.nextOpenSet != nil {
            return .rest(we, seconds: we.restSeconds)
        }
        return .exerciseDone(finished: we, next: nextExercise(after: group.last ?? we), restSeconds: we.restSeconds)
    }

    public static func supersetMembers(of we: WorkoutExercise) -> [WorkoutExercise] {
        guard let g = we.supersetGroup, let list = we.workout?.ordered else { return [we] }
        return list.filter { $0.supersetGroup == g }
    }

    /// The next exercise with open sets after `we`, wrapping round to the first.
    public static func nextExercise(after we: WorkoutExercise) -> WorkoutExercise? {
        guard let list = we.workout?.ordered else { return nil }
        let i = list.firstIndex { $0 === we } ?? -1
        let later = list.dropFirst(i + 1).first { $0.nextOpenSet != nil }
        return later ?? list.first { $0.nextOpenSet != nil }
    }

    // MARK: Personal records

    /// Stores a record for each kind `set` beats, keeping one per kind per workout. Returns the
    /// banner lines ("e1RM 250 lb"), empty when nothing was beaten or the exercise has no history
    /// (every first set would be a "PR").
    @discardableResult
    public static func recordPRs(for set: SetEntry, in context: ModelContext) -> [String] {
        guard let we = set.workoutExercise, set.kind.counts, set.weight > 0 || set.isDistance,
              set.hasAmount, let ex = we.exercise else { return [] }
        let hasHistory = !ex.finishedSessions.isEmpty
        var lines: [String] = []
        // Carries: heaviest bell and longest carry. Everything else: e1RM and heaviest.
        let candidates: [(PRKind, Double)] = set.isDistance
            ? [(.weight, set.weight), (.distance, set.distance)]
            : [(.e1RM, set.e1RM), (.weight, set.weight)]
        // Baseline from every earlier logged set, so history without stored records still counts.
        let earlier = (ex.workoutExercises ?? [])
            .filter { $0.workout?.endedAt != nil || $0 === we }
            .flatMap(\.completedSets)
            .filter { $0 !== set && $0.kind.counts }
        for (kind, value) in candidates {
            let fromHistory = earlier.map { $0.value(for: kind) }.max() ?? 0
            let best = max(ex.best(kind)?.value ?? 0, fromHistory)
            guard value > 0, value > best + 0.001 else { continue }
            // One record per kind per workout: drop the one this set just beat.
            for r in ex.records ?? [] where r.kind == kind && r.setEntry?.workoutExercise === we {
                context.delete(r)
            }
            context.insert(PersonalRecord(exercise: ex, set: set, kind: kind, value: value))
            if hasHistory {
                switch kind {
                case .e1RM: lines.append("e1RM \(Units.format(value.rounded())) \(Units.symbol)")
                case .weight: lines.append("Heaviest \(Units.format(value)) \(Units.symbol)")
                case .distance: lines.append("Longest \(Units.format(value)) \(Units.distanceSymbol)")
                }
            }
        }
        return lines
    }

    // MARK: Finish

    /// Whether a program workout ticks off its slot when nobody chose: once half the planned sets
    /// are logged (#43, decision 4).
    public static func countsForProgram(_ w: Workout, choice: Bool?) -> Bool {
        choice ?? (w.loggedShare >= 0.5)
    }

    /// Ends the workout: unticked sets and exercises with nothing logged are dropped, history
    /// snapshots are taken and the program moves on. The caller saves the context.
    public static func finish(_ w: Workout, countsForProgram: Bool, in context: ModelContext, now: Date = Date()) {
        if w.programVersion != nil { w.countsForProgram = countsForProgram }
        for we in w.ordered {
            for s in we.orderedSets where !s.isCompleted { context.delete(s) }
            if we.completedSets.isEmpty { context.delete(we) }
        }
        for we in w.ordered where we.modelContext != nil { we.snapshotExercise() }
        w.endedAt = now
        // A finished workout belongs to no device; the watch's is now ordinary history (#26).
        w.runningOn = nil
        w.programVersion?.program?.workoutSaved(w)
    }

    public static func defaultName(now: Date = Date()) -> String {
        switch Calendar.current.component(.hour, from: now) {
        case 5..<12: "Morning Workout"
        case 12..<17: "Afternoon Workout"
        default: "Evening Workout"
        }
    }
}
