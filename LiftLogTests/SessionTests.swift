import Foundation
import SwiftData
import Testing
@testable import LiftLog

/// The live workout: auto-fill, left/right sets, switch-sides rest, PRs.
@Suite("Workout session", .serialized)
struct SessionTests {
    private func start(_ exercises: [Exercise], ctx: ModelContext) -> WorkoutSession {
        let session = WorkoutSession(context: ctx)
        session.startEmpty()
        session.add(exercises: exercises)
        return session
    }

    // MARK: Auto-fill

    @Test func weightFillsOpenSetsBelowOnly() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("OHP", .barbell, in: ctx, bar: 45)
        let session = start([ex], ctx: ctx)
        let sets = try #require(session.workout?.ordered.first?.orderedSets)
        #expect(sets.count == 3)
        session.setWeight(100, on: sets[1])
        #expect(sets[0].weight == 0)
        #expect(sets[1].weight == 100)
        #expect(sets[2].weight == 100)
    }

    @Test func autoFillSkipsTickedSetsAndOtherKinds() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("OHP", .barbell, in: ctx, bar: 45)
        let session = start([ex], ctx: ctx)
        let we = try #require(session.workout?.ordered.first)
        let drop = session.addSet(to: we, kind: .drop)
        let sets = we.orderedSets
        sets[2].completedAt = Date()
        session.setAmount(8, on: sets[0])
        #expect(sets[1].reps == 8)
        #expect(sets[2].reps != 8, "ticked sets are never changed")
        #expect(drop.reps != 8, "drop sets don't take working-set values")
    }

    @Test func autoFillDoesNothingFromATickedSet() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("OHP", .barbell, in: ctx, bar: 45)
        let session = start([ex], ctx: ctx)
        let sets = try #require(session.workout?.ordered.first?.orderedSets)
        sets[0].completedAt = Date()
        session.setWeight(120, on: sets[0])
        #expect(sets[0].weight == 120)
        #expect(sets[1].weight == 0)
    }

    @Test func autoFillStaysInOneExercise() throws {
        let ctx = try TestStore.context()
        let a = TestStore.exercise("A", .barbell, in: ctx, bar: 45)
        let b = TestStore.exercise("B", .barbell, in: ctx, bar: 45)
        let session = start([a, b], ctx: ctx)
        let first = try #require(session.workout?.ordered.first?.orderedSets.first)
        session.setWeight(150, on: first)
        #expect(session.workout?.ordered.last?.orderedSets.allSatisfy { $0.weight == 0 } == true)
    }

    // MARK: Left / right

    @Test func unilateralExercisesGetLeftRightPairs() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bulgarian Split Squat", .dumbbell, in: ctx, unilateral: true)
        let session = start([ex], ctx: ctx)
        let we = try #require(session.workout?.ordered.first)
        let sides = we.orderedSets.map(\.side)
        #expect(sides == [.left, .right, .left, .right, .left, .right])
        #expect(we.workingNumber(of: we.orderedSets[2]) == 2)
        #expect(we.workingNumber(of: we.orderedSets[3]) == 2)
        #expect(we.partner(of: we.orderedSets[0]) === we.orderedSets[1])
    }

    @Test(arguments: [false, true]) func eitherSideStartsSwitchRestThenWatchTickStartsFullRest(rightFirst: Bool) async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bulgarian Split Squat", .dumbbell, in: ctx, unilateral: true)
        ex.sideRestSeconds = 20
        let session = start([ex], ctx: ctx)
        let we = try #require(session.workout?.ordered.first)
        let sets = we.orderedSets
        for s in sets { s.weight = 40; s.reps = 10 }

        session.tick(sets[rightFirst ? 1 : 0])
        #expect(session.sideRest)
        // Check the timer was set, not that it's still running: a slow CI simulator can take longer than 20 s here.
        #expect(session.restEndsAt != nil)
        #expect(session.tickTarget === sets[rightFirst ? 0 : 1])
        let sideLength = try #require(session.restEndsAt).timeIntervalSince(try #require(session.restStartedAt))
        #expect(abs(sideLength - 20) < 1)
        if !rightFirst { #expect(we.completedSetCount == 0) }

        session.handle(.tick)
        await TestStore.settle()
        #expect(!session.sideRest)
        let fullLength = try #require(session.restEndsAt).timeIntervalSince(try #require(session.restStartedAt))
        #expect(abs(fullLength - Double(we.restSeconds)) < 1)
        #expect(we.completedSetCount == 1)
        session.skipRest()
    }

    @Test func undoAndActionButtonDuringSwitchRest() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Lunge", .dumbbell, in: ctx, unilateral: true)
        ex.sideRestSeconds = 3600
        let session = start([ex], ctx: ctx)
        let we = try #require(session.current)
        let sets = we.orderedSets
        session.setWeight(30, on: sets[0])
        session.tick(sets[1])
        session.untick(sets[1])
        #expect(session.restEndsAt == nil)
        #expect(session.pane == .preSet(we))

        session.actionButtonPress()
        #expect(session.sideRest)
        session.actionButtonPress()
        #expect(!sets[1].isCompleted)
        session.actionButtonPress()
        #expect(sets[1].isCompleted)
        #expect(!session.sideRest)
        #expect(session.restEndsAt != nil)
        session.skipRest()
        await TestStore.settle()
    }

    @Test func switchRestClearsWhenThereIsNoFullRest() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Lunge", .dumbbell, in: ctx, unilateral: true)
        ex.sideRestSeconds = 3600
        let session = start([ex], ctx: ctx)
        let we = try #require(session.current)
        we.restSeconds = 0
        for set in we.orderedSets {
            set.weight = 30
            session.tick(set)
            if set.side == .right {
                #expect(!session.sideRest)
                #expect(session.restEndsAt == nil)
                if we.nextOpenSet != nil { #expect(session.pane == .preSet(we)) }
            }
        }
        await TestStore.settle()
    }

    @Test func switchRestClearsOnSupersetHandoff() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Lunge", .dumbbell, in: ctx, unilateral: true)
        ex.sideRestSeconds = 3600
        let row = TestStore.exercise("Row", .dumbbell, in: ctx)
        let session = start([ex, row], ctx: ctx)
        let exercises = try #require(session.workout?.ordered)
        for we in exercises { we.supersetGroup = 1 }
        session.setWeight(30, on: exercises[0].orderedSets[0])
        session.tick(exercises[0].orderedSets[0])
        session.handle(.tick)
        #expect(session.pane == .preSet(exercises[1]))
        #expect(session.restEndsAt == nil)
        #expect(!session.sideRest)
        await TestStore.settle()
    }

    @Test func zeroSideRestGoesStraightToTheRight() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Lunge", .dumbbell, in: ctx, unilateral: true)
        ex.sideRestSeconds = 0
        let session = start([ex], ctx: ctx)
        let sets = try #require(session.workout?.ordered.first?.orderedSets)
        sets[0].weight = 30; sets[0].reps = 8
        session.tick(sets[0])
        #expect(session.restEndsAt == nil)
        #expect(session.pane == .preSet(sets[0].workoutExercise!))
    }

    @Test func deletingOneSideDeletesThePair() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Single-Arm Press", .dumbbell, in: ctx, single: true, unilateral: true)
        let session = start([ex], ctx: ctx)
        let we = try #require(session.workout?.ordered.first)
        session.delete(we.orderedSets[3])
        #expect(we.orderedSets.count == 4)
        #expect(we.orderedSets.map(\.side) == [.left, .right, .left, .right])
    }

    @Test func addSetOnUnilateralAddsAPair() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Split Squat", .dumbbell, in: ctx, unilateral: true)
        let session = start([ex], ctx: ctx)
        let we = try #require(session.workout?.ordered.first)
        session.addSet(to: we)
        #expect(we.orderedSets.count == 8)
        #expect(we.orderedSets.suffix(2).map(\.side) == [.left, .right])
    }

    @Test(arguments: Equipment.allCases)
    func zeroWeightByEquipment(_ equipment: Equipment) async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Test", equipment, in: ctx)
        let session = start([ex], ctx: ctx)
        let set = try #require(session.tickTarget)
        let blocked = [Equipment.barbell, .dumbbell, .machine].contains(equipment)
        #expect(session.watchState.requiresWeight == blocked)
        session.handle(.tick)
        #expect(set.isCompleted == !blocked)
        if blocked {
            #expect(session.restEndsAt == nil)
            #expect(session.tickTarget === set)
            guard case .needsWeight = session.actionButtonPress() else {
                Issue.record("Expected the Action button to request a weight")
                return
            }
            session.setWeight(25, on: set)
            session.setWeight(0, on: set)
            #expect(set.weight == 0)
            #expect(set.workoutExercise?.orderedSets.last?.weight == 25)
            session.setWeight(25, on: set)
            session.tick(set)
            #expect(set.isCompleted)
            session.setWeight(0, on: set)
            #expect(set.weight == 25)
        }
        await TestStore.settle()
        session.skipRest()
    }

    @Test func unloadedDumbbellCarryCanBeLogged() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Carry", .dumbbell, in: ctx, tracking: .distance)
        let session = start([ex], ctx: ctx)
        let set = try #require(session.tickTarget)
        set.distance = 40
        session.tick(set)
        #expect(set.isCompleted)
        await TestStore.settle()
        session.skipRest()
    }

    // MARK: Ticking and PRs

    @Test func tickCopiesRepsFromThePreviousSetWhenEmpty() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Row", .barbell, in: ctx, bar: 45)
        let session = start([ex], ctx: ctx)
        let sets = try #require(session.workout?.ordered.first?.orderedSets)
        sets[0].weight = 135; sets[0].reps = 8
        session.tick(sets[0])
        sets[1].weight = 135; sets[1].reps = 0
        session.tick(sets[1])
        #expect(sets[1].reps == 8)
        await TestStore.settle()
        session.skipRest()
    }

    @Test func beatingHistoryCreatesPRs() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        TestStore.history(ex, sets: [(200, 5)], in: ctx)
        let session = start([ex], ctx: ctx)
        let set = try #require(session.workout?.ordered.first?.orderedSets.first)
        set.weight = 210; set.reps = 5
        session.tick(set)
        await TestStore.waitUntil { (set.records ?? []).count >= 2 }
        let kinds = Set((set.records ?? []).map(\.kind))
        #expect(kinds == [.e1RM, .weight])
        #expect(session.prBanner != nil)
        session.skipRest()
    }

    @Test func carryPRsAreHeaviestAndLongest() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Farmer's Carry", .dumbbell, in: ctx, tracking: .distance)
        let session = start([ex], ctx: ctx)
        let set = try #require(session.workout?.ordered.first?.orderedSets.first)
        set.weight = 70; set.distance = 40
        session.tick(set)
        await TestStore.waitUntil { (set.records ?? []).count >= 2 }
        let kinds = Set((set.records ?? []).map(\.kind))
        #expect(kinds == [.weight, .distance])
        session.skipRest()
    }

    @Test func untickRemovesRecords() async throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        let session = start([ex], ctx: ctx)
        let set = try #require(session.workout?.ordered.first?.orderedSets.first)
        set.weight = 100; set.reps = 5
        session.tick(set)
        await TestStore.waitUntil { !(set.records ?? []).isEmpty }
        #expect(!(set.records ?? []).isEmpty)
        session.untick(set)
        await TestStore.waitUntil { (set.records ?? []).isEmpty }
        #expect((set.records ?? []).isEmpty)
        session.skipRest()
    }
}
