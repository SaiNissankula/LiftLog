import Foundation
import SwiftData
import Testing
@testable import LiftLog

/// Watch commands run once, only while fresh, and only on the set the watch showed (#67).
@Suite("Watch commands", .serialized)
struct WatchCommandTests {
    private func session() throws -> WorkoutSession {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        let r = Routine(name: "Push")
        ctx.insert(r)
        let item = RoutineExercise(exercise: ex, order: 0)
        item.targetSets = 3
        item.routine = r
        ctx.insert(item)
        let s = WorkoutSession(context: ctx)
        s.start(routine: r)
        for set in s.workout?.ordered.first?.orderedSets ?? [] { set.weight = 135 }
        return s
    }

    private func ticked(_ s: WorkoutSession) -> Int {
        s.workout?.completedSets.count ?? 0
    }

    @Test func theSameEnvelopeTwiceTicksOnce() throws {
        let s = try session()
        let e = WatchEnvelope(.tick, setUID: s.tickTarget?.uid)
        s.handle(e)
        s.skipRest()
        s.handle(e)   // the queued fallback after a failed message
        #expect(ticked(s) == 1)
    }

    @Test func aLatePressDoesNothing() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        let r = Routine(name: "Push")
        ctx.insert(r)
        let item = RoutineExercise(exercise: ex, order: 0)
        item.routine = r
        ctx.insert(item)
        let s = WorkoutSession(context: ctx)
        s.handle(WatchEnvelope(.press, sentAt: Date().addingTimeInterval(-3600)))
        #expect(!s.isActive)
        s.handle(WatchEnvelope(.press))
        #expect(s.isActive)
    }

    @Test func aTickMeantForAnotherSetIsDropped() throws {
        let s = try session()
        let first = s.tickTarget?.uid
        s.handle(WatchEnvelope(.tick, setUID: first))
        s.skipRest()
        // A second tap the watch sent while still showing set 1.
        s.handle(WatchEnvelope(.tick, setUID: first))
        #expect(ticked(s) == 1)
        s.handle(WatchEnvelope(.tick, setUID: s.tickTarget?.uid))
        #expect(ticked(s) == 2)
    }

    @Test func theWatchGetsTheSetAndTheStep() throws {
        let s = try session()
        let st = s.watchState
        #expect(st.setUID == s.tickTarget?.uid)
        #expect(st.weightStep == Units.current.smallestJump)
    }

    @Test func envelopesRoundTrip() throws {
        let e = WatchEnvelope(.adjustWeight(1), setUID: "abc")
        let back = try #require(WatchEnvelope.decode(e.encoded()))
        #expect(back.id == e.id)
        #expect(back.setUID == "abc")
        guard case .adjustWeight(1) = back.command else { Issue.record("command changed"); return }
    }
}
