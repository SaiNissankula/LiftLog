import Foundation
import SwiftData
import Testing
@testable import LiftLog

/// The phone's side of a workout started on the watch (#26): the "Make phone primary" bar shows
/// what the watch reports, and taking over makes the workout the phone's own.
@MainActor
@Suite("Phone takes over a watch workout", .serialized)
struct WatchTakeoverPhoneTests {
    private func status(_ name: String = "Pull A", sets: Int = 2) -> WatchWorkoutStatus {
        WatchWorkoutStatus(uid: "w1", name: name, startedAt: Date(timeIntervalSinceNow: -600), setsDone: sets)
    }

    @Test func theBarFollowsWhatTheWatchReports() throws {
        let running = status()
        let data = try JSONEncoder().encode(running)
        #expect(PhoneSync.watchStatus(["watchWorkout": data]) == .some(running), "a running workout shows the bar")
        #expect(PhoneSync.watchStatus(["watchIdle": true]) == .some(nil), "idle hides it")
        #expect(PhoneSync.watchStatus(["other": 1]) == nil, "a context that doesn't say leaves it alone")

        let sync = PhoneSync.shared
        sync.setWatchStatus(status())
        #expect(sync.watchWorkout?.name == "Pull A")
        sync.setWatchStatus(nil)
        #expect(sync.watchWorkout == nil)
    }

    @Test func takingOverMakesItThePhonesWorkout() throws {
        let ctx = try TestStore.context()
        let bench = TestStore.exercise("Bench Press", .barbell, in: ctx, bar: 45)
        // The watch's workout, as it would be in the watch's own store.
        let onWatch = Workout(name: "Push")
        ctx.insert(onWatch)
        let we = WorkoutExercise(exercise: bench, order: 0)
        we.workout = onWatch
        ctx.insert(we)
        for i in 0..<3 {
            let s = SetEntry(index: i, weight: 185, reps: 5)
            if i < 2 { s.completedAt = Date(timeIntervalSinceNow: Double(i - 3) * 120) }
            s.workoutExercise = we
            ctx.insert(s)
        }
        let restEnd = Date(timeIntervalSinceNow: 90)
        let snap = WatchWorkoutSnapshot(onWatch, restStartedAt: Date(timeIntervalSinceNow: -30), restEndsAt: restEnd)
        onWatch.runningOn = "handedOff"
        try ctx.save()

        let sync = PhoneSync.shared
        sync.setWatchStatus(status("Push"))
        let session = WorkoutSession(context: ctx)
        sync.finishTakeOver(snap, context: ctx, session: session)

        let w = try #require(session.workout)
        #expect(w !== onWatch && w.uid == onWatch.uid && w.runningOn == nil)
        #expect(w.completedSets.count == 2, "sets logged on the watch carry over")
        #expect(session.isActive)
        #expect(session.restEndsAt == restEnd, "the rest running on the watch keeps going here")
        #expect(sync.watchWorkout == nil, "the bar goes away")

        // Once maintenance runs, History holds the phone's copy only.
        StoreMaintenance.run(ctx)
        try ctx.save()
        #expect(try ctx.fetch(FetchDescriptor<Workout>()).map(\.uid) == [w.uid])
    }

    @Test func nothingToHandOverExplainsWhy() throws {
        let ctx = try TestStore.context()
        let sync = PhoneSync.shared
        sync.setWatchStatus(status())
        let session = WorkoutSession(context: ctx)
        sync.finishTakeOver(nil, context: ctx, session: session)
        #expect(session.workout == nil)
        #expect(sync.takeoverProblem == "The watch has no workout to hand over.")
        #expect(sync.watchWorkout == nil)
    }
}
