import Foundation
import SwiftData

/// A program is a repeating queue of 1 to 14 slots, each a routine or a rest day. It tracks what's done this cycle, not dates:
/// dates only feed hints. One program is active at a time.
///
/// Progress isn't stored as a list. It's worked out from the workouts that counted toward the
/// program since `cycleStartedAt`, so an edit (a new version) or a sync from another device
/// can't leave it out of step.
@Model
public final class Program {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var name: String = ""
    public var createdAt: Date = Date()
    public var isActive: Bool = false
    /// Workouts that ended at or before this belong to earlier cycles.
    public var cycleStartedAt: Date = Date()
    public var cyclesCompleted: Int = 0
    /// Rest days taken as planned and stepped over, from completed cycles.
    public var restsTaken: Int = 0
    public var restsSkipped: Int = 0
    /// Workouts left undone when a cycle was restarted. With the workouts that counted, this
    /// gives "planned workouts done".
    public var workoutsDropped: Int = 0
    /// When the long-break question ("resume or restart?") was last answered.
    public var breakAnsweredAt: Date?
    @Relationship(deleteRule: .cascade, inverse: \ProgramVersion.program)
    public var versions: [ProgramVersion]? = []

    public init(name: String) {
        self.name = name
        self.createdAt = Date()
        self.cycleStartedAt = Date()
    }

    /// Rest days included (Sai, Dec 6).
    public static let maxSlots = 14
    public static let longBreakDays = 10
}

/// The cycle as it was at one point. Editing a program that has workouts logged against it makes a
/// new version, so past workouts keep the version they ran.
@Model
public final class ProgramVersion {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var program: Program?
    public var number: Int = 1
    public var createdAt: Date = Date()
    @Relationship(deleteRule: .cascade, inverse: \ProgramSlot.version)
    public var slots: [ProgramSlot]? = []
    @Relationship(deleteRule: .nullify, inverse: \Workout.programVersion)
    public var workouts: [Workout]? = []

    public init(number: Int) {
        self.number = number
        self.createdAt = Date()
    }

    public var orderedSlots: [ProgramSlot] { (slots ?? []).sorted { $0.order < $1.order } }
}

/// One workout in the cycle. The same routine can fill more than one slot.
@Model
public final class ProgramSlot {
    /// A stable id that survives sync, for matching records across devices.
    public var uid: String = UUID().uuidString
    public var version: ProgramVersion?
    public var routine: Routine?
    public var order: Int = 0
    /// A planned rest day. It has no routine and fills in by itself (see `Program.state`).
    public var isRest: Bool = false

    public init(routine: Routine, order: Int) {
        self.routine = routine
        self.order = order
    }

    public init(restAt order: Int) {
        self.order = order
        self.isRest = true
    }

    public var isUsable: Bool { isRest || routine != nil }
    public var title: String { isRest ? "Rest" : routine?.name ?? "" }
}

// MARK: - Progress

/// Where the current cycle stands. Positions index into `Program.cycle`.
public struct CycleState {
    public var done: Set<Int> = []
    /// Rest slots that filled in because a whole day passed with no workout.
    public var rested: Set<Int> = []
    /// Rest slots stepped over because a program workout started while rest was next.
    public var skipped: Set<Int> = []
    /// When each done slot was done (for a rest, the day it filled in).
    public var doneAt: [Int: Date] = [:]
    /// Set when every slot is done: the moment the next cycle starts.
    public var completedAt: Date?

    /// The first slot not done.
    public func next(in count: Int) -> Int? { (0..<count).first { !done.contains($0) } }
}

public extension Program {
    /// The active program, if there is one. With two marked active (a sync race), the newest wins.
    static func active(in context: ModelContext) -> Program? {
        let d = FetchDescriptor<Program>(predicate: #Predicate { $0.isActive },
                                         sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        return (try? context.fetch(d))?.first
    }

    var currentVersion: ProgramVersion? { (versions ?? []).max { $0.number < $1.number } }

    /// The current cycle, in order: routines and rest days. Slots whose routine was deleted drop out.
    var cycle: [ProgramSlot] { (currentVersion?.orderedSlots ?? []).filter(\.isUsable) }

    /// Finished workouts that counted toward this program, oldest first, from every version.
    var countedWorkouts: [Workout] {
        (versions ?? []).flatMap { $0.workouts ?? [] }
            .filter { $0.countsForProgram && $0.endedAt != nil }
            .sorted { $0.endedAt! < $1.endedAt! }
    }

    /// Counted workouts in the current cycle.
    var cycleWorkouts: [Workout] { countedWorkouts.filter { $0.endedAt! > cycleStartedAt } }

    /// Replays the cycle so far (#43, decisions 2 and 7):
    /// - Workouts can be done in any order. A workout from the current version fills its own slot;
    ///   one from an older version fills the first open slot with the same routine.
    /// - A rest slot that's next fills in for each whole calendar day with no workout at all.
    /// - Starting a program workout while rest is next steps over that rest (and any right after it).
    /// It never blocks anything and never needs a tap.
    func state(now: Date = Date()) -> CycleState {
        let slots = cycle
        var st = CycleState()
        guard !slots.isEmpty else { return st }
        let cal = Calendar.current
        let current = currentVersion
        var lastDay = cal.startOfDay(for: cycleStartedAt)
        func next() -> Int? { slots.indices.first { !st.done.contains($0) } }
        func finishIfDone(_ at: Date) { if st.completedAt == nil, st.done.count == slots.count { st.completedAt = at } }
        func rest(until day: Date) {
            var empty = (cal.dateComponents([.day], from: lastDay, to: day).day ?? 0) - 1
            while empty > 0, st.completedAt == nil, let i = next(), slots[i].isRest {
                st.done.insert(i)
                st.rested.insert(i)
                empty -= 1
                lastDay = cal.date(byAdding: .day, value: 1, to: lastDay) ?? day
                st.doneAt[i] = lastDay
                finishIfDone(cal.date(byAdding: .day, value: 1, to: lastDay) ?? day)
            }
        }
        let mine = Set(cycleWorkouts.map(\.persistentModelID))
        for w in finishedWorkouts() {
            guard st.completedAt == nil else { break }
            rest(until: cal.startOfDay(for: w.startedAt))
            guard st.completedAt == nil else { break }
            if mine.contains(w.persistentModelID) {
                while let i = next(), slots[i].isRest {
                    st.done.insert(i)
                    st.skipped.insert(i)
                    st.doneAt[i] = w.startedAt
                }
                if w.programVersion === current, let i = slots.firstIndex(where: { $0.order == w.programSlot }),
                   !st.done.contains(i), !slots[i].isRest, slots[i].routine === w.routine {
                    st.done.insert(i)
                    st.doneAt[i] = w.endedAt
                } else if let i = slots.indices.first(where: {
                    !st.done.contains($0) && !slots[$0].isRest && slots[$0].routine === w.routine }) {
                    st.done.insert(i)
                    st.doneAt[i] = w.endedAt
                }
                finishIfDone(w.endedAt!)
            }
            lastDay = max(lastDay, cal.startOfDay(for: w.endedAt!))
        }
        if st.completedAt == nil { rest(until: cal.startOfDay(for: now)) }
        return st
    }

    /// Every finished workout since this cycle started, program or not, oldest first. Any workout
    /// means the day wasn't a rest day.
    private func finishedWorkouts() -> [Workout] {
        let since = cycleStartedAt
        let d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt != nil && $0.endedAt! > since },
                                         sortBy: [SortDescriptor(\.endedAt)])
        if let ctx = modelContext, let all = try? ctx.fetch(d) { return all }
        return cycleWorkouts
    }

    var donePositions: Set<Int> { state().done }

    /// The first slot not done this cycle: a routine or a rest day.
    var nextUp: ProgramSlot? {
        let done = donePositions
        return cycle.indices.first { !done.contains($0) }.map { cycle[$0] }
    }

    /// The first routine not done this cycle, past any rest that's next. What the Action button starts.
    var nextWorkout: ProgramSlot? { remaining.first { !$0.isRest } }

    /// Slots left this cycle, in order, next up first.
    var remaining: [ProgramSlot] {
        let done = donePositions
        return cycle.indices.filter { !done.contains($0) }.map { cycle[$0] }
    }

    var progress: (done: Int, total: Int) { (donePositions.count, cycle.count) }

    /// Starts the next cycle when this one is done (a workout or a rest day finished it), and adds
    /// its rest days to the totals. Call after saving a workout and when showing the program.
    func rollOver(now: Date = Date()) {
        for _ in 0..<50 {
            let st = state(now: now)
            guard let end = st.completedAt else { return }
            cyclesCompleted += 1
            restsTaken += st.rested.count
            restsSkipped += st.skipped.count
            cycleStartedAt = end
        }
    }

    /// Called after a workout is saved.
    func workoutSaved(_ workout: Workout) { rollOver(now: workout.endedAt ?? Date()) }

    /// Days since the last counted workout, when it's been at least `longBreakDays`, there's
    /// progress to lose, and the question hasn't been answered since.
    func longBreak(now: Date = Date()) -> Int? {
        guard let last = countedWorkouts.last?.endedAt, progress.done > 0 else { return nil }
        if let answered = breakAnsweredAt, answered > last { return nil }
        let days = Calendar.current.dateComponents([.day], from: last, to: now).day ?? 0
        return days >= Self.longBreakDays ? days : nil
    }

    func resumeAfterBreak(now: Date = Date()) { breakAnsweredAt = now }

    func restartCycle(now: Date = Date()) {
        workoutsDropped += remaining.filter { !$0.isRest }.count
        cycleStartedAt = now
        breakAnsweredAt = now
    }

    /// Makes this the one active program. Turning one on starts a fresh cycle.
    func activate(in context: ModelContext, now: Date = Date()) {
        let all = (try? context.fetch(FetchDescriptor<Program>())) ?? []
        for p in all where p !== self && p.isActive { p.isActive = false }
        if !isActive {
            isActive = true
            cycleStartedAt = now
            breakAnsweredAt = nil
        }
    }
}

// MARK: - Editing

public extension Program {
    /// A new program with an empty first version.
    static func make(named name: String, in context: ModelContext) -> Program {
        let p = Program(name: name)
        context.insert(p)
        let v = ProgramVersion(number: 1)
        context.insert(v)
        v.program = p
        return p
    }

    /// The version edits go into: the current one while nothing's been logged against it,
    /// otherwise a copy with the next number.
    func editableVersion(in context: ModelContext) -> ProgramVersion {
        let old = currentVersion
        if let old, (old.workouts ?? []).isEmpty { return old }
        let next = ProgramVersion(number: (old?.number ?? 0) + 1)
        context.insert(next)
        next.program = self
        for s in old?.orderedSlots ?? [] where s.isUsable {
            let copy = s.isRest ? ProgramSlot(restAt: s.order) : ProgramSlot(routine: s.routine!, order: s.order)
            context.insert(copy)
            copy.version = next
        }
        return next
    }

    /// Adds a workout to the end of the cycle. False when the cycle is already full.
    @discardableResult
    func add(_ routine: Routine, in context: ModelContext) -> Bool {
        append(in: context) { ProgramSlot(routine: routine, order: $0) }
    }

    /// Adds a rest day to the end of the cycle. False when the cycle is already full.
    @discardableResult
    func addRest(in context: ModelContext) -> Bool {
        append(in: context) { ProgramSlot(restAt: $0) }
    }

    /// Puts a routine, or a rest day when `routine` is nil, at `index` in the cycle (the end when
    /// nil or past it). False when the cycle is already full. The Mac builder drops slots this way.
    @discardableResult
    func insert(_ routine: Routine?, at index: Int?, in context: ModelContext) -> Bool {
        let made = routine.map { r in append(in: context) { ProgramSlot(routine: r, order: $0) } }
            ?? append(in: context) { ProgramSlot(restAt: $0) }
        guard made, let index, index < cycle.count - 1 else { return made }
        move(fromOffsets: IndexSet(integer: cycle.count - 1), toOffset: max(index, 0), in: context)
        return true
    }

    private func append(in context: ModelContext, _ make: (Int) -> ProgramSlot) -> Bool {
        guard cycle.count < Self.maxSlots else { return false }
        let v = editableVersion(in: context)
        let slot = make((v.orderedSlots.last?.order ?? -1) + 1)
        context.insert(slot)
        slot.version = v
        return true
    }

    /// Moves slots with the same meaning as SwiftUI's `onMove`, with offsets into `cycle`.
    func move(fromOffsets offsets: IndexSet, toOffset destination: Int, in context: ModelContext) {
        let v = editableVersion(in: context)
        var list = v.orderedSlots.filter(\.isUsable)
        let moving = offsets.sorted().map { list[$0] }
        let before = offsets.filter { $0 < destination }.count
        for i in offsets.sorted(by: >) { list.remove(at: i) }
        list.insert(contentsOf: moving, at: min(destination - before, list.count))
        for (i, s) in list.enumerated() { s.order = i }
    }

    /// Removes the slot at `index` in `cycle`.
    func remove(at index: Int, in context: ModelContext) {
        let v = editableVersion(in: context)
        let list = v.orderedSlots.filter(\.isUsable)
        guard list.indices.contains(index) else { return }
        let gone = list[index]
        gone.version = nil
        context.delete(gone)
        for (i, s) in list.filter({ $0 !== gone }).enumerated() { s.order = i }
    }
}

// MARK: - Plan

public extension Program {
    /// Working sets the cycle plans for each muscle (the first muscle of each exercise), most first.
    var plannedSets: [(muscle: String, sets: Int)] {
        var counts: [String: Int] = [:]
        for slot in cycle {
            for item in slot.routine?.orderedItems ?? [] {
                counts[item.exercise?.primaryMuscle ?? "Other", default: 0] += item.targetSets
            }
        }
        return counts.map { ($0.key, $0.value) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
    }

    /// Distinct routines in the cycle, in cycle order.
    var routines: [Routine] {
        var seen = Set<PersistentIdentifier>()
        return cycle.compactMap(\.routine).filter { seen.insert($0.persistentModelID).inserted }
    }
}

// MARK: - Balance and adherence

/// Sets for one muscle: done in the last seven days against planned per cycle.
public nonisolated struct MuscleBalance: Sendable, Equatable {
    public let muscle: String
    public let done: Int
    public let planned: Int

    public init(muscle: String, done: Int, planned: Int) {
        self.muscle = muscle
        self.done = done
        self.planned = planned
    }
}

public extension Program {
    /// The rolling seven days that end now, so it runs from this weekday last week to today
    /// (Sai, Dec 6: "wed to wed").
    static func lastSevenDays(now: Date = Date()) -> DateInterval {
        DateInterval(start: Calendar.current.date(byAdding: .day, value: -7, to: now) ?? now, end: now)
    }

    /// Working sets per muscle from every finished workout in `window`, program or not, next to
    /// the sets the cycle plans. Planned muscles come first, most planned first. Passive: it's
    /// shown, never nudged.
    func balance(workouts: [Workout], in window: DateInterval) -> [MuscleBalance] {
        var done: [String: Int] = [:]
        for w in workouts {
            guard let end = w.endedAt, window.contains(end) else { continue }
            for we in w.ordered {
                let n = we.completedSetCount
                if n > 0 { done[we.exercise?.primaryMuscle ?? "Other", default: 0] += n }
            }
        }
        let plan = plannedSets
        let planned = Dictionary(plan.map { ($0.muscle, $0.sets) }, uniquingKeysWith: +)
        let extra = done.keys.filter { planned[$0] == nil }
            .sorted { done[$0]! != done[$1]! ? done[$0]! > done[$1]! : $0 < $1 }
        return (plan.map(\.muscle) + extra).map {
            MuscleBalance(muscle: $0, done: done[$0] ?? 0, planned: planned[$0] ?? 0)
        }
    }

    /// Workouts that counted, against those plus the ones dropped by a restart. Nil before any.
    var plannedWorkoutsDone: (done: Int, planned: Int)? {
        let done = countedWorkouts.count
        let planned = done + workoutsDropped
        return planned == 0 ? nil : (done, planned)
    }

    /// Rest days taken as planned, out of all rest days in completed cycles. Nil before any.
    var restsAsPlanned: (taken: Int, planned: Int)? {
        let planned = restsTaken + restsSkipped
        return planned == 0 ? nil : (restsTaken, planned)
    }
}

// MARK: - Hints

public extension Routine {
    /// Muscle groups this routine trains first, without "Other".
    var muscles: Set<String> {
        Set(orderedItems.compactMap { $0.exercise?.primaryMuscle }.filter { $0 != "Other" })
    }

    /// A soft hint when this routine hits a muscle trained in the last two days, such as
    /// "Quads trained yesterday". It never blocks anything.
    func overlapHint(recent workouts: [Workout], now: Date = Date()) -> String? {
        let mine = muscles
        guard !mine.isEmpty else { return nil }
        let cal = Calendar.current
        var lastDay: [String: Int] = [:]
        for w in workouts {
            guard let end = w.endedAt else { continue }
            let days = cal.dateComponents([.day], from: cal.startOfDay(for: end), to: cal.startOfDay(for: now)).day ?? 99
            guard (0...2).contains(days) else { continue }
            for we in w.ordered where we.completedSetCount > 0 {
                guard let m = we.exercise?.primaryMuscle, mine.contains(m) else { continue }
                lastDay[m] = min(lastDay[m] ?? days, days)
            }
        }
        guard let nearest = lastDay.values.min() else { return nil }
        let names = Muscles.all.filter { lastDay[$0] == nearest }
        let list = names.count > 2 ? "\(names[0]), \(names[1]) and \(names.count - 2) more"
            : names.joined(separator: " and ")
        let when = nearest == 0 ? "today" : nearest == 1 ? "yesterday" : "\(nearest) days ago"
        return "\(list) trained \(when)"
    }
}

public extension Workout {
    /// Sets logged and sets planned, a left-and-right pair counting once.
    var loggedSets: (logged: Int, planned: Int) {
        let all = ordered.flatMap(\.orderedSets).filter(\.isSetMarker)
        return (all.filter(\.isCompleted).count, all.count)
    }

    /// Sets logged against sets planned, to preselect "count it" when ending early.
    var loggedShare: Double {
        let (logged, planned) = loggedSets
        return planned == 0 ? 0 : Double(logged) / Double(planned)
    }
}
