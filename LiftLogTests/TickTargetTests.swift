import Foundation
import SwiftData
import Testing
@testable import LiftLog

/// The bottom Tick button logs the set you're looking at (F16), and a mid-workout rest change
/// stays in this workout (#87).
@Suite("Tick target and rest", .serialized)
struct TickTargetTests {
    private func start(_ names: [String], ctx: ModelContext) -> WorkoutSession {
        let exercises = names.map { TestStore.exercise($0, .cable, in: ctx) }
        let session = WorkoutSession(context: ctx)
        session.startEmpty()
        session.add(exercises: exercises)
        return session
    }

    private func show(_ sets: [SetEntry], in session: WorkoutSession) {
        for s in sets { session.setRow(s, isVisible: true) }
    }

    // MARK: F16

    @Test func tickButtonDoesNotLogASetThatIsOffScreen() async throws {
        let ctx = try TestStore.context()
        let session = start(["Bench Press", "Triceps Pushdown"], ctx: ctx)
        let list = try #require(session.workout?.ordered)
        let (bench, triceps) = (list[0], list[1])
        session.startNext(triceps)
        // Bench Press fills the screen; Triceps Pushdown is scrolled away.
        show(bench.orderedSets, in: session)
        #expect(session.tickTarget?.workoutExercise === triceps)
        #expect(!session.tickTargetInView)

        session.tickButtonPress()
        #expect(triceps.completedSetCount == 0, "nothing is logged blind")
        #expect(bench.completedSetCount == 0)
        #expect(session.reveal == triceps.persistentModelID, "the press scrolls to the set instead")

        // Once the set is in view, the same press logs it.
        show(triceps.orderedSets, in: session)
        #expect(session.tickTargetInView)
        session.tickButtonPress()
        #expect(triceps.completedSetCount == 1)
        session.skipRest()
        await TestStore.settle()
    }

    @Test func scrolledAwaySetsAreNoLongerInView() throws {
        let ctx = try TestStore.context()
        let session = start(["Curl"], ctx: ctx)
        let set = try #require(session.tickTarget)
        session.setRow(set, isVisible: true)
        #expect(session.tickTargetInView)
        session.setRow(set, isVisible: false)
        #expect(!session.tickTargetInView)
    }

    @Test func workingOnAnotherCardMovesTheTickTarget() throws {
        let ctx = try TestStore.context()
        let session = start(["Bench Press", "Triceps Pushdown"], ctx: ctx)
        let list = try #require(session.workout?.ordered)
        session.startNext(list[1])
        session.editing(list[0])
        #expect(session.current === list[0])
        #expect(session.tickTarget?.workoutExercise === list[0])
        #expect(session.pane == .preSet(list[0]))
    }

    @Test func untickingInAnotherExerciseMovesTheTickTargetBack() async throws {
        let ctx = try TestStore.context()
        let session = start(["Bench Press", "Triceps Pushdown"], ctx: ctx)
        let list = try #require(session.workout?.ordered)
        let (bench, triceps) = (list[0], list[1])
        bench.restSeconds = 0
        for s in bench.orderedSets { s.reps = 8; session.tick(s) }
        #expect(session.current === triceps)

        // A Bench Press set was logged by mistake: reopening it puts Tick back on Bench Press.
        let reopened = bench.orderedSets[2]
        session.untick(reopened)
        #expect(session.current === bench)
        #expect(session.tickTarget === reopened)
        await TestStore.settle()
    }

    @Test func untickInTheCurrentExerciseKeepsTheRest() async throws {
        let ctx = try TestStore.context()
        let session = start(["Bench Press"], ctx: ctx)
        let we = try #require(session.current)
        we.restSeconds = 3600
        let first = we.orderedSets[0]
        first.reps = 8
        session.tick(first)
        session.tick(we.orderedSets[1])
        session.untick(we.orderedSets[1])
        #expect(session.pane == .resting(we), "undo in the same exercise doesn't cancel the rest view")
        session.skipRest()
        await TestStore.settle()
    }

    // MARK: #87

    @Test func midWorkoutRestChangeLeavesTheExerciseDefault() throws {
        let ctx = try TestStore.context()
        let session = start(["Bench Press"], ctx: ctx)
        let we = try #require(session.current)
        let ex = try #require(we.exercise)
        let before = ex.defaultRestSeconds

        session.setRest(240, for: we)
        #expect(we.restSeconds == 240, "this workout uses the new rest")
        #expect(ex.defaultRestSeconds == before, "the exercise default is unchanged")

        // The next time the exercise is added, it starts from the untouched default.
        session.add(exercises: [ex])
        #expect(session.workout?.ordered.last?.restSeconds == before)
    }

    @Test func restChangeUsesTheNewValueForTheTimer() async throws {
        let ctx = try TestStore.context()
        let session = start(["Bench Press"], ctx: ctx)
        let we = try #require(session.current)
        session.setRest(240, for: we)
        let set = we.orderedSets[0]
        set.reps = 8
        session.tick(set)
        let length = try #require(session.restEndsAt).timeIntervalSince(try #require(session.restStartedAt))
        #expect(abs(length - 240) < 1)
        session.skipRest()
        await TestStore.settle()
    }

    @Test func makeDefaultChangesTheExerciseDefault() throws {
        let ctx = try TestStore.context()
        let session = start(["Bench Press"], ctx: ctx)
        let we = try #require(session.current)
        session.setRest(90, for: we, makeDefault: true)
        #expect(we.restSeconds == 90)
        #expect(we.exercise?.defaultRestSeconds == 90)
    }
}
