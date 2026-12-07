import Foundation
import SwiftData
import Testing
import LiftLogKit

/// The workout rules the iPhone and the standalone watch share (#69, #26).
@Suite("Workout engine", .serialized)
struct WorkoutEngineTests {
    final class Store {
        let container: ModelContainer
        let context: ModelContext
        init() throws {
            container = try LiftLogStore.container(cloud: false, inMemory: true)
            context = ModelContext(container)
        }
        func exercise(_ name: String, _ eq: Equipment = .barbell) -> Exercise {
            let e = Exercise(name: name, equipment: eq, primary: ["Chest"])
            context.insert(e)
            return e
        }
        func routine(_ exercises: [Exercise], sets: Int = 3) -> Routine {
            let r = Routine(name: "Day")
            context.insert(r)
            for e in exercises { r.insert(e, in: context).targetSets = sets }
            return r
        }
        /// Ticks every open set at `weight` × `reps` and saves the workout.
        func log(_ r: Routine, weight: Double, reps: Int, at date: Date) -> Workout {
            let w = WorkoutEngine.start(routine: r, in: context)
            w.startedAt = date
            for we in w.ordered {
                for s in we.orderedSets {
                    s.weight = weight
                    s.reps = reps
                    _ = WorkoutEngine.tick(s, now: date)
                    WorkoutEngine.recordPRs(for: s, in: context)
                }
            }
            WorkoutEngine.finish(w, countsForProgram: true, in: context, now: date.addingTimeInterval(3600))
            return w
        }
    }

    @Test func startCopiesLastTime() throws {
        let store = try Store()
        let bench = store.exercise("Bench")
        let r = store.routine([bench])
        _ = store.log(r, weight: 185, reps: 6, at: Date(timeIntervalSinceNow: -86_400))
        let w = WorkoutEngine.start(routine: r, in: store.context)
        let sets = try #require(w.ordered.first).orderedSets
        #expect(sets.count == 3)
        #expect(sets.allSatisfy { $0.weight == 185 && $0.reps == 6 && !$0.isCompleted })
    }

    @Test func zeroWeightBarbellCantBeTicked() throws {
        let store = try Store()
        let w = WorkoutEngine.start(routine: store.routine([store.exercise("Squat")]), in: store.context)
        let s = try #require(w.ordered.first?.orderedSets.first)
        s.reps = 5
        #expect(WorkoutEngine.tick(s) == nil)
        #expect(!s.isCompleted)
    }

    @Test func tickRestsThenMovesOn() throws {
        let store = try Store()
        let r = store.routine([store.exercise("Bench"), store.exercise("Row")], sets: 2)
        let w = WorkoutEngine.start(routine: r, in: store.context)
        let bench = w.ordered[0], row = w.ordered[1]
        for s in w.ordered.flatMap(\.orderedSets) { s.weight = 100; s.reps = 5 }
        #expect(WorkoutEngine.tick(bench.orderedSets[0]) == .rest(bench, seconds: bench.restSeconds))
        #expect(WorkoutEngine.tick(bench.orderedSets[1]) == .exerciseDone(finished: bench, next: row, restSeconds: bench.restSeconds))
        #expect(WorkoutEngine.tickTarget(in: w, current: row) === row.orderedSets[0])
    }

    @Test func supersetsAlternate() throws {
        let store = try Store()
        let r = store.routine([store.exercise("Curl", .dumbbell), store.exercise("Pushdown", .cable)], sets: 2)
        r.toggleSuperset(r.orderedItems[0])
        let w = WorkoutEngine.start(routine: r, in: store.context)
        let a = w.ordered[0], b = w.ordered[1]
        for s in w.ordered.flatMap(\.orderedSets) { s.weight = 30; s.reps = 10 }
        #expect(WorkoutEngine.tick(a.orderedSets[0]) == .supersetNext(b))
        #expect(WorkoutEngine.tick(b.orderedSets[0]) == .rest(a, seconds: b.restSeconds))
    }

    @Test func finishDropsOpenSetsAndEmptyExercises() throws {
        let store = try Store()
        let r = store.routine([store.exercise("Bench"), store.exercise("Row")], sets: 3)
        let w = WorkoutEngine.start(routine: r, in: store.context)
        let s = w.ordered[0].orderedSets[0]
        s.weight = 100; s.reps = 5
        _ = WorkoutEngine.tick(s)
        WorkoutEngine.finish(w, countsForProgram: false, in: store.context)
        try store.context.save()
        #expect(w.endedAt != nil)
        #expect(w.ordered.filter { $0.modelContext != nil }.count == 1)
        #expect(w.completedSets.count == 1)
    }

    /// One PR rule: what a live session records matches a rebuild from the same history.
    @Test func livePRsMatchARebuild() throws {
        let store = try Store()
        let bench = store.exercise("Bench")
        let r = store.routine([bench], sets: 1)
        let day: TimeInterval = 86_400
        for (i, (wt, reps)) in [(135.0, 5), (145.0, 5), (140.0, 8), (150.0, 3)].enumerated() {
            _ = store.log(r, weight: wt, reps: reps, at: Date(timeIntervalSince1970: 1_000_000 + Double(i) * day))
        }
        try store.context.save()
        let live = Set((bench.records ?? []).map { "\($0.kind.rawValue) \($0.value)" })
        Records.rebuild(bench, context: store.context)
        try store.context.save()
        let rebuilt = Set((bench.records ?? []).map { "\($0.kind.rawValue) \($0.value)" })
        #expect(!live.isEmpty)
        #expect(live == rebuilt)
    }
}

/// Taking over a workout the watch started (#26).
@Suite("Watch takeover", .serialized)
struct WatchTakeoverTests {
    @Test func snapshotRebuildsTheWorkoutOnThePhone() throws {
        // Two stores stand in for the watch and the phone, sharing the library (as iCloud would).
        let watch = try WorkoutEngineTests.Store(), phone = try WorkoutEngineTests.Store()
        let wBench = watch.exercise("Bench")
        let pBench = phone.exercise("Bench")
        pBench.uid = wBench.uid
        let w = WorkoutEngine.start(routine: watch.routine([wBench], sets: 3), in: watch.context)
        w.runningOn = "watch"
        for s in w.ordered[0].orderedSets { s.weight = 100; s.reps = 5 }
        _ = WorkoutEngine.tick(w.ordered[0].orderedSets[0])
        _ = WorkoutEngine.tick(w.ordered[0].orderedSets[1])
        WorkoutEngine.addSet(to: w.ordered[0], in: watch.context)

        let snap = WatchWorkoutSnapshot(w)
        let data = try JSONEncoder().encode(snap)
        let copy = try JSONDecoder().decode(WatchWorkoutSnapshot.self, from: data).apply(to: phone.context)
        try phone.context.save()

        #expect(copy.uid == w.uid && copy.runningOn == nil && copy.endedAt == nil)
        #expect(copy.ordered.count == 1)
        #expect(copy.ordered[0].exercise === pBench)
        #expect(copy.ordered[0].orderedSets.count == 4)
        #expect(copy.completedSets.count == 2)
        #expect(Set(copy.ordered[0].orderedSets.map(\.uid)) == Set(w.ordered[0].orderedSets.map(\.uid)))

        // Applying again (a repeated message) updates the same copy.
        let again = snap.apply(to: phone.context)
        try phone.context.save()
        #expect(again === copy)
        #expect(try phone.context.fetchCount(FetchDescriptor<Workout>()) == 1)
    }

    @Test func theWatchCopyIsDroppedOnceThePhoneHasItsOwn() throws {
        let store = try WorkoutEngineTests.Store()
        let bench = store.exercise("Bench")
        let watchCopy = WorkoutEngine.start(routine: store.routine([bench]), in: store.context)
        watchCopy.runningOn = "watch"
        try store.context.save()
        StoreMaintenance.run(store.context)
        #expect(try store.context.fetchCount(FetchDescriptor<Workout>()) == 1, "still running on the watch: kept")

        let phoneCopy = WatchWorkoutSnapshot(watchCopy).apply(to: store.context)
        try store.context.save()
        #expect(try store.context.fetchCount(FetchDescriptor<Workout>()) == 2)
        StoreMaintenance.run(store.context)
        try store.context.save()
        let left = try store.context.fetch(FetchDescriptor<Workout>())
        #expect(left.count == 1)
        #expect(left.first === phoneCopy)
    }

    /// The watch's handed-off copy can reach the phone through iCloud long after the phone saved
    /// its own: the phone's copy stays, with every set, and History shows one workout.
    @Test func aLateWatchCopyNeverDuplicatesHistory() throws {
        let store = try WorkoutEngineTests.Store()
        let bench = store.exercise("Bench")
        let watchCopy = WorkoutEngine.start(routine: store.routine([bench], sets: 3), in: store.context)
        for s in watchCopy.ordered[0].orderedSets { s.weight = 100; s.reps = 5 }
        _ = WorkoutEngine.tick(watchCopy.ordered[0].orderedSets[0])
        let snap = WatchWorkoutSnapshot(watchCopy)
        store.context.delete(watchCopy)   // not synced yet: only the snapshot reached the phone
        try store.context.save()

        let phoneCopy = snap.apply(to: store.context)
        for s in phoneCopy.ordered[0].orderedSets where !s.isCompleted { _ = WorkoutEngine.tick(s) }
        WorkoutEngine.finish(phoneCopy, countsForProgram: true, in: store.context)
        try store.context.save()

        // Later, the watch's copy syncs in, marked handed off, with only the first set.
        let late = Workout(name: phoneCopy.name)
        late.uid = phoneCopy.uid
        late.runningOn = "handedOff"
        store.context.insert(late)
        try store.context.save()
        StoreMaintenance.run(store.context)
        try store.context.save()

        let left = try store.context.fetch(FetchDescriptor<Workout>())
        #expect(left.count == 1)
        #expect(left.first === phoneCopy)
        #expect(phoneCopy.completedSets.count == 3)
    }

    /// A workout logged on the watch with no phone or network syncs later as plain history,
    /// and maintenance on the phone keeps it.
    @Test func anOfflineWatchWorkoutIsKept() throws {
        let store = try WorkoutEngineTests.Store()
        let w = WorkoutEngine.start(routine: store.routine([store.exercise("Bench")], sets: 2), in: store.context)
        w.runningOn = "watch"
        for s in w.ordered[0].orderedSets { s.weight = 100; s.reps = 5; _ = WorkoutEngine.tick(s) }
        WorkoutEngine.finish(w, countsForProgram: true, in: store.context)
        try store.context.save()
        StoreMaintenance.run(store.context)
        try store.context.save()
        let left = try store.context.fetch(FetchDescriptor<Workout>())
        #expect(left.count == 1)
        #expect(left.first?.completedSets.count == 2)
    }

    @Test func finishingOnTheWatchMakesOrdinaryHistory() throws {
        let store = try WorkoutEngineTests.Store()
        let w = WorkoutEngine.start(routine: store.routine([store.exercise("Bench")]), in: store.context)
        w.runningOn = "watch"
        WorkoutEngine.finish(w, countsForProgram: true, in: store.context)
        #expect(w.runningOn == nil && w.endedAt != nil)
    }
}
