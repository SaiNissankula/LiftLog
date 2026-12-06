import Foundation
import SwiftData
import Testing
@testable import LiftLog

/// Starting and saving workouts against the active program (#43).
@Suite("Program workouts", .serialized)
struct ProgramSessionTests {
    private func routine(_ name: String, _ ex: Exercise, in ctx: ModelContext) -> Routine {
        let r = Routine(name: name)
        ctx.insert(r)
        r.insert(ex, in: ctx).targetSets = 4
        return r
    }

    private func setup() throws -> (ModelContext, WorkoutSession, Program, Routine, Routine) {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Squat", .barbell, in: ctx, bar: 45)
        let upper = routine("Upper", ex, in: ctx), lower = routine("Lower", ex, in: ctx)
        let p = Program.make(named: "Upper/Lower", in: ctx)
        p.add(upper, in: ctx)
        p.add(lower, in: ctx)
        p.activate(in: ctx, now: Date().addingTimeInterval(-60))
        try ctx.save()
        return (ctx, WorkoutSession(context: ctx), p, upper, lower)
    }

    private func logSets(_ session: WorkoutSession, _ n: Int) {
        let sets = session.workout?.ordered.flatMap(\.orderedSets) ?? []
        for s in sets.prefix(n) { s.weight = 135; s.reps = 5; s.completedAt = Date() }
    }

    @Test func actionButtonStartsNextUpAndSavingTicksItOff() throws {
        let (_, session, p, upper, lower) = try setup()
        #expect(session.upNextRoutine() === upper)
        session.actionButtonPress()
        #expect(session.workout?.routine === upper)
        #expect(session.workout?.programSlot == p.cycle[0].order)
        logSets(session, 4)
        session.save()
        #expect(p.progress == (1, 2))
        #expect(session.upNextRoutine() === lower)
    }

    @Test func aRoutineFromTheListCountsOnlyWhenItsNextUp() throws {
        let (_, session, p, _, lower) = try setup()
        session.start(routine: lower)
        #expect(session.workout?.programVersion == nil, "Lower isn't next up, so it's a one-off")
        logSets(session, 4)
        session.save()
        #expect(p.progress == (0, 2))

        // From the program card, any open slot counts.
        session.start(routine: lower, slot: p.cycle[1])
        logSets(session, 4)
        session.save()
        #expect(p.progress == (1, 2))
        #expect(p.nextUp?.routine?.name == "Upper")
    }

    @Test func endingEarlyCountsFromHalfTheSetsUnlessKeptPending() throws {
        let (_, session, p, upper, _) = try setup()
        session.start(routine: upper)
        logSets(session, 1)
        #expect(session.countsForProgram == false, "1 of 4 sets: preselects pending")
        session.save()
        #expect(p.progress == (0, 2))

        session.start(routine: upper)
        logSets(session, 2)
        #expect(session.countsForProgram == true, "2 of 4 sets: preselects count")
        session.programChoice = false
        session.save()
        #expect(p.progress == (0, 2))

        session.start(routine: upper)
        logSets(session, 1)
        session.programChoice = true
        session.save()
        #expect(p.progress == (1, 2))
    }

    @Test func withoutAProgramRotationStillWorks() throws {
        let (ctx, session, p, upper, lower) = try setup()
        p.isActive = false
        try ctx.save()
        #expect(session.upNextRoutine() === upper)
        session.start(routine: upper)
        #expect(session.workout?.programVersion == nil)
        logSets(session, 4)
        session.save()
        #expect(session.upNextRoutine() === lower)
    }

    @Test func theWatchShowsNextUpWithTheProgram() throws {
        let (ctx, session, p, upper, _) = try setup()
        p.addRest(in: ctx)
        let st = session.watchState
        #expect(st.upNext == upper.name)
        #expect(st.programLine == "Upper/Lower · 0 of 3")
        #expect(st.restNext == false)
    }

    @Test func restNextStillStartsTheNextWorkout() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Squat", .barbell, in: ctx, bar: 45)
        let a = routine("A", ex, in: ctx), b = routine("B", ex, in: ctx)
        let p = Program.make(named: "AB", in: ctx)
        p.add(a, in: ctx)
        p.addRest(in: ctx)
        p.add(b, in: ctx)
        p.activate(in: ctx, now: Date().addingTimeInterval(-60))
        let session = WorkoutSession(context: ctx)
        session.actionButtonPress()
        logSets(session, 4)
        session.save()
        #expect(p.nextUp?.isRest == true)
        #expect(session.upNextRoutine() === b)
        #expect(session.watchState.restNext == true)
        session.actionButtonPress()
        #expect(session.workout?.routine === b)
        logSets(session, 4)
        session.save()
        #expect(p.cyclesCompleted == 1, "training through the rest stepped over it and finished the cycle")
        #expect(p.restsSkipped == 1)
    }
}
