import Foundation
import SwiftData
import Testing
@testable import LiftLog

/// One press: start the next routine, skip rest, or log the next set.
@Suite("Action button", .serialized)
struct ActionButtonTests {
    private func routine(_ name: String, _ ex: Exercise, created: Int, in ctx: ModelContext) -> Routine {
        let r = Routine(name: name)
        r.createdAt = Date(timeIntervalSince1970: TimeInterval(created))
        ctx.insert(r)
        let item = RoutineExercise(exercise: ex, order: 0)
        item.routine = r
        ctx.insert(item)
        return r
    }

    private func performed(_ r: Routine, daysAgo: Int, in ctx: ModelContext) {
        let w = Workout(name: r.name, routine: r)
        w.startedAt = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
        w.endedAt = w.startedAt.addingTimeInterval(3600)
        ctx.insert(w)
    }

    @Test func routinesRunInRotation() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        let a = routine("Upper A", ex, created: 1, in: ctx)
        let b = routine("Lower A", ex, created: 2, in: ctx)
        let c = routine("Upper B", ex, created: 3, in: ctx)
        let session = WorkoutSession(context: ctx)
        #expect(session.upNextRoutine() === a, "nothing done yet: the first routine")
        performed(a, daysAgo: 3, in: ctx)
        performed(b, daysAgo: 1, in: ctx)
        #expect(session.upNextRoutine() === c)
        performed(c, daysAgo: 0, in: ctx)
        #expect(session.upNextRoutine() === a, "wraps around")
    }

    @Test func emptyRoutinesAreSkipped() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        ctx.insert(Routine(name: "Empty"))
        let real = routine("Real", ex, created: 5, in: ctx)
        #expect(WorkoutSession(context: ctx).upNextRoutine() === real)
    }

    @Test func pressesStartThenTickThenSkipRest() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        _ = routine("Push", ex, created: 1, in: ctx)
        let session = WorkoutSession(context: ctx)

        guard case .started(let name) = session.actionButtonPress() else { Issue.record("should start"); return }
        #expect(name == "Push")
        let we = try #require(session.workout?.ordered.first)
        let first = try #require(we.orderedSets.first)
        first.weight = 185; first.reps = 5

        guard case .ticked(let label) = session.actionButtonPress() else { Issue.record("should tick"); return }
        #expect(label == "Bench 185 lb × 5")
        #expect(first.isCompleted)
        #expect(session.restEndsAt != nil)

        // A slow CI runner can outlast the rest, so push its end well out before pressing.
        session.adjustRest(by: 3600)
        guard case .skippedRest = session.actionButtonPress() else { Issue.record("should skip rest"); return }
        #expect(!session.isResting)
        #expect(we.orderedSets[1].isCompleted == false, "skipping rest doesn't log a set")
        await TestStore.settle()
    }

    @Test func noRoutinesStartsAnEmptyWorkout() throws {
        let ctx = try TestStore.context()
        let session = WorkoutSession(context: ctx)
        guard case .started = session.actionButtonPress() else { Issue.record("should start"); return }
        #expect(session.isActive)
        guard case .allDone = session.actionButtonPress() else { Issue.record("nothing to tick"); return }
    }

    @Test func idleWatchStateNamesTheNextRoutine() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        _ = routine("Push", ex, created: 1, in: ctx)
        let session = WorkoutSession(context: ctx)
        #expect(session.watchState.upNext == "Push", "complications show it when idle")
        _ = session.actionButtonPress()
        #expect(session.watchState.active)
        #expect(session.watchState.upNext == nil)
    }

    @Test func watchPressCommandRoundTrips() throws {
        let decoded = WatchCommand.decode(WatchCommand.press.encoded())
        guard case .press = decoded else { Issue.record("press didn't decode"); return }
    }
}
