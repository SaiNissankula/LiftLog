import Foundation
import Observation
import SwiftData

/// A workout the watch runs on its own, phone or no phone (#26). Same rules as the phone
/// (`WorkoutEngine`), its own store, synced through iCloud. The phone can take it over.
@Observable
final class WatchWorkout {
    private(set) var workout: Workout?
    private(set) var current: WorkoutExercise?
    private(set) var restStartedAt: Date?
    private(set) var restEndsAt: Date?
    private(set) var sideRest = false
    /// The last finished workout, for the summary screen. Cleared by Done.
    var summary: WatchSummary?
    /// Bumped on every change, so the model rebuilds the state the screens read.
    private(set) var revision = 0

    @ObservationIgnored let context: ModelContext

    init(context: ModelContext) {
        self.context = context
        resume()
    }

    var isActive: Bool { workout != nil }
    var isResting: Bool { (restEndsAt ?? .distantPast) > Date() }
    var tickTarget: SetEntry? { WorkoutEngine.tickTarget(in: workout, current: current) }

    /// A set picked with ‹ › or from the workout list; nil follows the set Tick logs next.
    private var pickedUID: String?
    /// Every set of the workout, in order: what ‹ › walk through.
    var allSets: [SetEntry] { workout?.ordered.flatMap(\.orderedSets) ?? [] }
    /// The set on screen. Done sets can be picked too, to fix their numbers or untick them.
    /// With every set done, the last one.
    var selected: SetEntry? {
        if let uid = pickedUID, let s = allSets.first(where: { $0.uid == uid }) { return s }
        return tickTarget
    }

    // MARK: Library

    /// Routines with exercises, in the order the phone lists them.
    var routines: [Routine] {
        let all = (try? context.fetch(FetchDescriptor<Routine>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        return all.filter { !$0.orderedItems.isEmpty }
    }

    var upNext: Routine? { WorkoutEngine.upNextRoutine(in: context) }

    /// "PPL + Upper · 3 of 6" when a program is running.
    var programLine: String? {
        guard let p = Program.active(in: context), !p.cycle.isEmpty else { return nil }
        let progress = p.progress
        return "\(p.name.isEmpty ? "Program" : p.name) · \(progress.done) of \(progress.total)"
    }

    var restNext: Bool { Program.active(in: context)?.nextUp?.isRest ?? false }

    // MARK: Start / finish

    func startUpNext() {
        if let slot = WorkoutEngine.upNextSlot(in: context), let r = slot.routine {
            start(r, slot: slot)
        } else if let r = upNext {
            start(r)
        } else {
            startEmpty()
        }
    }

    func start(_ routine: Routine, slot: ProgramSlot? = nil) {
        begin(WorkoutEngine.start(routine: routine, slot: slot, in: context))
    }

    func startEmpty() {
        let w = Workout(name: WorkoutEngine.defaultName())
        context.insert(w)
        begin(w)
    }

    private func begin(_ w: Workout) {
        w.runningOn = "watch"
        summary = nil
        workout = w
        current = w.ordered.first
        stopRest()
        save()
    }

    /// Saves the workout as history. Returns what the summary shows.
    func finish(heartRate: Double?, calories: Double?) {
        guard let w = workout else { return }
        // A first-ever session sets a record on every set: only beaten history counts as a PR.
        let prs = w.prs.compactMap { r -> String? in
            guard let we = r.setEntry?.workoutExercise,
                  r.exercise?.finishedSessions.contains(where: { $0.workout !== w }) == true else { return nil }
            return "\(we.name) \(r.valueText)"
        }
        WorkoutEngine.finish(w, countsForProgram: WorkoutEngine.countsForProgram(w, choice: nil), in: context)
        summary = WatchSummary(name: w.name, duration: w.duration, sets: w.completedSets.filter(\.isSetMarker).count,
                               prs: prs, avgHeartRate: heartRate, calories: calories)
        save()
        reset()
    }

    func discard() {
        if let w = workout { context.delete(w) }
        save()
        reset()
    }

    /// The phone takes over: hands back the workout as it stands and lets go of it. The watch's
    /// copy is marked so the phone's copy wins once iCloud brings both together.
    func handOff() -> WatchWorkoutSnapshot? {
        guard let w = workout else { return nil }
        let snap = WatchWorkoutSnapshot(w, restStartedAt: isResting ? restStartedAt : nil,
                                        restEndsAt: isResting ? restEndsAt : nil)
        w.runningOn = "handedOff"
        save()
        reset()
        return snap
    }

    private func reset() {
        stopRest()
        workout = nil
        current = nil
        pickedUID = nil
        bump()
    }

    private func resume() {
        var d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil && $0.runningOn == "watch" },
                                         sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        d.fetchLimit = 1
        guard let w = try? context.fetch(d).first else { return }
        workout = w
        current = w.ordered.first { !$0.isDone } ?? w.ordered.first
        let defaults = UserDefaults.standard
        if let end = defaults.object(forKey: "watchRestEndsAt") as? Date, end > Date() {
            restEndsAt = end
            restStartedAt = defaults.object(forKey: "watchRestStartedAt") as? Date ?? Date()
            sideRest = defaults.bool(forKey: "watchSideRest")
        }
    }

    // MARK: Sets

    // MARK: Moving between sets

    /// One set back or forward through the whole workout. With every set done, back starts
    /// from the end.
    func move(by step: Int) {
        let all = allSets
        guard !all.isEmpty else { return }
        guard let s = selected, let i = all.firstIndex(where: { $0 === s }) else {
            if step < 0, let last = all.last { pick(last) }
            return
        }
        guard all.indices.contains(i + step) else { return }
        pick(all[i + step])
    }

    var canMoveBack: Bool { selected.map { s in allSets.first !== s } ?? !allSets.isEmpty }
    var canMoveForward: Bool { selected.map { s in allSets.last !== s } ?? false }

    /// The exercise's next open set, else its last one.
    func open(_ we: WorkoutExercise) {
        guard let s = we.nextOpenSet ?? we.orderedSets.last else { return }
        pick(s)
    }

    private func pick(_ s: SetEntry) {
        // An open set makes its exercise the one Tick follows; a done one is only being looked at.
        if !s.isCompleted, let we = s.workoutExercise { current = we }
        pickedUID = s === tickTarget ? nil : s.uid
        bump()
    }

    // MARK: Sets

    /// Ticks the set on screen, or unticks it when it's already done. False when it can't be
    /// ticked (no set, or a barbell at 0).
    @discardableResult
    func tick() -> Bool {
        guard let set = selected else { return false }
        if set.isCompleted {
            untick(set)
            return true
        }
        guard let step = WorkoutEngine.tick(set) else { return false }
        pickedUID = nil
        WorkoutEngine.recordPRs(for: set, in: context)
        switch step {
        case .switchSides(let we, let secs):
            current = we
            if secs > 0 { startRest(secs, side: true, at: set.completedAt) } else { stopRest() }
        case .supersetNext(let partner):
            if sideRest { stopRest() }
            current = partner
        case .rest(let we, let secs):
            current = we
            startRest(secs)
        case .exerciseDone(_, let next, let secs):
            current = next
            if next != nil { startRest(secs) } else { stopRest() }
        }
        save()
        return true
    }

    /// Reopens a done set. Its records go; the next tick records them again.
    private func untick(_ set: SetEntry) {
        if sideRest, set.completedAt == restStartedAt { stopRest() }
        set.completedAt = nil
        for r in set.records ?? [] { context.delete(r) }
        if let we = set.workoutExercise { current = we }
        pickedUID = set === tickTarget ? nil : set.uid
        save()
    }

    func adjustWeight(by steps: Int) {
        guard let s = selected else { return }
        s.weight = max(0, s.weight + Double(steps) * Units.current.smallestJump)
        edited(s)
    }

    func setWeight(_ value: Double) {
        guard let s = selected, value != s.weight else { return }
        s.weight = max(0, value)
        edited(s)
    }

    func adjustAmount(by steps: Int) {
        guard let s = selected else { return }
        s.amount = max(0, s.amount + Double(steps) * (s.isDistance ? Units.distanceStep : 1))
        edited(s)
    }

    func setAmount(_ value: Double) {
        guard let s = selected, value != s.amount else { return }
        s.amount = max(0, value)
        edited(s)
    }

    /// A done set's new numbers can make or lose a record.
    private func edited(_ s: SetEntry) {
        if s.isCompleted {
            for r in s.records ?? [] { context.delete(r) }
            WorkoutEngine.recordPRs(for: s, in: context)
        }
        save()
    }

    /// RPE on the set on screen: none, then 6 to 10 in halves, then none again.
    func cycleRPE() {
        guard let s = selected else { return }
        switch s.rpe {
        case nil: s.rpe = 6
        case let r? where r >= 10: s.rpe = nil
        case let r?: s.rpe = r + 0.5
        }
        save()
    }

    /// The library, for adding an exercise on the watch.
    var exercises: [Exercise] {
        ((try? context.fetch(FetchDescriptor<Exercise>(sortBy: [SortDescriptor(\.name)]))) ?? [])
    }

    /// Adds an exercise at the end, with sets copied from last time, and makes it the one up next.
    func addExercise(_ exercise: Exercise) {
        guard let w = workout, let we = WorkoutEngine.add([exercise], to: w, in: context) else { return }
        if current == nil || current?.isDone == true { current = we }
        save()
    }

    /// One more set on the exercise on screen, copied from the set above. It is the next one up.
    func addSet() {
        guard let we = selected?.workoutExercise ?? current ?? workout?.ordered.last else { return }
        WorkoutEngine.addSet(to: we, in: context)
        current = we
        pickedUID = nil
        save()
    }

    // MARK: Rest

    private func startRest(_ seconds: Int, side: Bool = false, at start: Date? = nil) {
        guard seconds > 0 else {
            stopRest()
            return
        }
        sideRest = side
        restStartedAt = start ?? Date()
        restEndsAt = Date().addingTimeInterval(TimeInterval(seconds))
        persistRest()
    }

    func adjustRest(by seconds: Int) {
        guard let end = restEndsAt else { return }
        restEndsAt = max(Date().addingTimeInterval(1), end.addingTimeInterval(TimeInterval(seconds)))
        persistRest()
        bump()
    }

    func stopRest() {
        restEndsAt = nil
        restStartedAt = nil
        sideRest = false
        persistRest()
        bump()
    }

    private func persistRest() {
        let d = UserDefaults.standard
        d.set(restEndsAt, forKey: "watchRestEndsAt")
        d.set(restStartedAt, forKey: "watchRestStartedAt")
        d.set(sideRest, forKey: "watchSideRest")
    }

    // MARK: State for the screens

    private func save() {
        context.saveOrReport("this workout")
        bump()
    }

    private func bump() { revision &+= 1 }

    /// The same state the phone sends, so the set and rest screens draw either.
    var state: WatchState {
        var st = WatchState()
        guard let w = workout else { return st }
        st.active = true
        st.workoutName = w.name
        st.startedAt = w.startedAt
        st.unit = Units.symbol
        st.weightStep = Units.current.smallestJump
        let all = w.ordered.flatMap(\.orderedSets).filter { $0.kind != .warmup && $0.isSetMarker }
        st.totalSets = all.count
        st.doneSets = all.filter(\.isCompleted).count
        if let s = selected, let we = s.workoutExercise {
            st.hasSet = true
            st.setUID = s.uid
            st.exercise = we.name
            if let n = we.workingNumber(of: s) {
                let total = we.orderedSets.filter { $0.kind != .warmup && $0.isSetMarker }.count
                st.setTitle = "Set \(n) of \(total)" + (s.side.map { " · \($0 == .left ? "Left" : "Right")" } ?? "")
            } else {
                st.setTitle = "Warmup"
            }
            st.requiresWeight = WorkoutEngine.requiresWeight(s)
            st.weight = s.weight
            st.reps = s.isDistance ? Int(s.distance) : s.reps
            st.repsUnit = s.isDistance ? Units.distanceSymbol : nil
            st.rpe = s.rpe
            st.lastTime = lastTime(for: s, in: we)
            st.setDone = s.isCompleted
        }
        st.canBack = canMoveBack
        st.canForward = canMoveForward
        if isResting {
            st.restStartedAt = restStartedAt
            st.restEndsAt = restEndsAt
            st.restLabel = sideRest ? "Switch sides" : nil
        }
        return st
    }

    /// "last 135 × 8": the same set last session.
    private func lastTime(for s: SetEntry, in we: WorkoutExercise) -> String? {
        guard let prev = we.previousSession, let n = we.workingNumber(of: s) else { return nil }
        let rows = prev.orderedSets.filter { $0.kind != .warmup && $0.side == s.side }
        guard n - 1 < rows.count else { return nil }
        return "last \(rows[n - 1].label)"
    }

    /// What the phone's take-over bar shows.
    var status: WatchWorkoutStatus? {
        guard let w = workout else { return nil }
        return WatchWorkoutStatus(uid: w.uid, name: w.name, startedAt: w.startedAt,
                                  setsDone: w.completedSets.filter(\.isSetMarker).count)
    }
}

struct WatchSummary: Equatable {
    var name: String
    var duration: TimeInterval
    var sets: Int
    var prs: [String]
    var avgHeartRate: Double?
    var calories: Double?
}
