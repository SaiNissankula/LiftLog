import Foundation
import SwiftData
import Testing
@testable import LiftLog

@Suite("Equipment, volume and labels", .serialized)
struct ModelTests {
    private func set(_ ex: Exercise, weight: Double, reps: Int = 0, distance: Double = 0,
                     kind: SetKind = .working, in ctx: ModelContext) -> SetEntry {
        let w = Workout(name: "T")
        ctx.insert(w)
        let we = WorkoutExercise(exercise: ex, order: 0)
        we.workout = w
        ctx.insert(we)
        let s = SetEntry(index: 0, kind: kind, weight: weight, reps: reps, distance: distance)
        s.workoutExercise = we
        s.completedAt = Date()
        ctx.insert(s)
        return s
    }

    @Test func dumbbellPairCountsBothBellsInVolume() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("DB Bench", .dumbbell, in: ctx)
        #expect(ex.bells == 2)
        #expect(set(ex, weight: 50, reps: 10, in: ctx).volume == 1000)
    }

    @Test func singleBellCountsOnce() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("KB Swing", .kettlebell, in: ctx, single: true)
        #expect(ex.bells == 1)
        #expect(set(ex, weight: 53, reps: 15, in: ctx).volume == 795)
    }

    @Test func barbellAndCableCountOnce() throws {
        let ctx = try TestStore.context()
        let bar = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        let cable = TestStore.exercise("Pushdown", .cable, in: ctx)
        #expect(set(bar, weight: 200, reps: 5, in: ctx).volume == 1000)
        #expect(set(cable, weight: 50, reps: 10, in: ctx).volume == 500)
    }

    @Test func warmupsAndCarriesDontCountTowardVolume() throws {
        let ctx = try TestStore.context()
        let bar = TestStore.exercise("Bench", .barbell, in: ctx, bar: 45)
        let carry = TestStore.exercise("Farmer's Carry", .dumbbell, in: ctx, tracking: .distance)
        #expect(set(bar, weight: 135, reps: 5, kind: .warmup, in: ctx).volume == 0)
        #expect(set(carry, weight: 70, distance: 40, in: ctx).volume == 0)
    }

    @Test func carriesHaveNoE1RMAndLabelWithDistance() throws {
        let ctx = try TestStore.context()
        let carry = TestStore.exercise("Farmer's Carry", .dumbbell, in: ctx, tracking: .distance)
        let s = set(carry, weight: 70, distance: 40, in: ctx)
        #expect(s.isDistance)
        #expect(s.e1RM == 0)
        #expect(s.label == "70 × 40 yd")
        #expect(s.fullLabel == "70 lb × 40 yd")
        #expect(s.value(for: .distance) == 40)
    }

    @Test func amountMapsToRepsOrDistance() throws {
        let ctx = try TestStore.context()
        let bench = set(TestStore.exercise("Bench", .barbell, in: ctx, bar: 45), weight: 100, reps: 5, in: ctx)
        bench.amount = 8
        #expect(bench.reps == 8)
        let carry = set(TestStore.exercise("Carry", .kettlebell, in: ctx, tracking: .distance), weight: 24, in: ctx)
        carry.amount = 30
        #expect(carry.distance == 30 && carry.reps == 0)
    }

    @Test func loadingVisualPicksTheRightCard() throws {
        let ctx = try TestStore.context()
        #expect(TestStore.exercise("Bench", .barbell, in: ctx, bar: 45).usesPlates)
        #expect(TestStore.exercise("Leg Press", .machine, in: ctx, plateLoaded: true).usesPlates)
        let pin = TestStore.exercise("Chest Press", .machine, in: ctx)
        #expect(!pin.usesPlates && pin.usesStack)
        #expect(TestStore.exercise("Pushdown", .cable, in: ctx).usesStack)
        let db = TestStore.exercise("DB Row", .dumbbell, in: ctx)
        #expect(!db.usesPlates && !db.usesStack && db.usesHandWeights)
        #expect(TestStore.exercise("KB", .kettlebell, in: ctx).usesHandWeights)
    }

    @Test func stackStepDefaultsByUnitAndCanBeSet() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Pushdown", .cable, in: ctx)
        #expect(ex.stackIncrement == 10)
        ex.stackStep = 7.5
        #expect(ex.stackIncrement == 7.5)
    }

    @Test func seedAddsKettlebellsCarriesAndUnilateralFlags() throws {
        let ctx = try TestStore.context()
        SeedData.seedIfNeeded(ctx)
        let all = try ctx.fetch(FetchDescriptor<Exercise>())
        func named(_ n: String) -> Exercise? { all.first { $0.name == n } }
        #expect(named("Kettlebell Swing")?.equipment == .kettlebell)
        #expect(named("Farmer's Carry")?.tracking == .distance)
        #expect(named("Suitcase Carry")?.singleBell == true)
        #expect(named("Bulgarian Split Squat")?.unilateral == true)
        #expect(named("Leg Press")?.plateLoaded == true)
        #expect(named("Bench Press")?.unilateral == false)
    }
}
