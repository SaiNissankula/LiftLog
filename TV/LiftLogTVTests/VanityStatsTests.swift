import Foundation
import SwiftData
import Testing
@testable import LiftLogTV

@MainActor
struct VanityStatsTests {
    let cal = Calendar(identifier: .gregorian)
    let now = Date(timeIntervalSince1970: 1_796_000_000)   // a fixed "today"

    private func context() throws -> ModelContext {
        ModelContext(try LiftLogStore.container(cloud: false, inMemory: true))
    }

    @discardableResult
    private func log(_ ctx: ModelContext, _ name: String, daysAgo: Int, weight: Double, reps: Int,
                     sets: Int = 3, unit: String? = "lb", finished: Bool = true) -> Workout {
        let start = cal.date(byAdding: .day, value: -daysAgo, to: now)!
        let ex = (try? ctx.fetch(FetchDescriptor<Exercise>()))?.first { $0.name == name }
            ?? { let e = Exercise(name: name, equipment: .barbell, primary: ["Chest"]); ctx.insert(e); return e }()
        let w = Workout(name: "W")
        w.startedAt = start
        w.endedAt = finished ? start.addingTimeInterval(3600) : nil
        w.unitRaw = unit
        ctx.insert(w)
        let we = WorkoutExercise(exercise: ex, order: 0)
        we.workout = w
        ctx.insert(we)
        for i in 0..<sets {
            let s = SetEntry(index: i, weight: weight, reps: reps)
            s.completedAt = start
            s.workoutExercise = we
            ctx.insert(s)
        }
        return w
    }

    private func stats(_ ctx: ModelContext) throws -> VanityStats {
        VanityStats(workouts: try ctx.fetch(FetchDescriptor<Workout>()),
                    records: try ctx.fetch(FetchDescriptor<PersonalRecord>()),
                    unit: .lb, now: now, calendar: cal)
    }

    @Test func emptyStoreHasNothing() throws {
        let s = try stats(try context())
        #expect(s.workoutCount == 0)
        #expect(s.strongest == nil)
        #expect(s.streak == .init(longest: 0, current: 0))
    }

    @Test func strongestMostHitAndTotals() throws {
        let ctx = try context()
        log(ctx, "Squat", daysAgo: 10, weight: 315, reps: 5)
        log(ctx, "Bench Press", daysAgo: 9, weight: 225, reps: 5, sets: 5)
        log(ctx, "Bench Press", daysAgo: 2, weight: 230, reps: 5, sets: 5)
        log(ctx, "Deadlift", daysAgo: 1, weight: 500, reps: 1, finished: false)   // unfinished: ignored
        let s = try stats(ctx)
        #expect(s.workoutCount == 3)
        #expect(s.strongest?.exercise == "Squat")
        #expect(s.mostHit == .init(exercise: "Bench Press", sets: 10, workouts: 2))
        #expect(s.setCount == 13)
        let expected: Double = 4725 + 5625 + 5750   // 315×5×3 + 225×5×5 + 230×5×5
        #expect(s.lifetimeVolume == expected)
    }

    @Test func kilogramWorkoutsAreConverted() throws {
        let ctx = try context()
        log(ctx, "Squat", daysAgo: 3, weight: 100, reps: 1, sets: 1, unit: "kg")
        log(ctx, "Bench Press", daysAgo: 2, weight: 200, reps: 1, sets: 1, unit: "lb")
        let s = try stats(ctx)
        #expect(s.strongest?.exercise == "Squat")   // 220 lb beats 200 lb
    }

    @Test func gainsRankByPercentInsideWindow() throws {
        let ctx = try context()
        log(ctx, "Bench Press", daysAgo: 200, weight: 100, reps: 5)   // outside the window
        log(ctx, "Bench Press", daysAgo: 60, weight: 200, reps: 5)
        log(ctx, "Bench Press", daysAgo: 5, weight: 220, reps: 5)     // +10%
        log(ctx, "Row", daysAgo: 50, weight: 100, reps: 8)
        log(ctx, "Row", daysAgo: 4, weight: 125, reps: 8)             // +25%
        log(ctx, "Curl", daysAgo: 4, weight: 40, reps: 10)            // one session: left out
        let s = try stats(ctx)
        #expect(s.gains.map(\.exercise) == ["Row", "Bench Press"])
        #expect(abs(s.gains[0].percent - 25) < 0.001)
        #expect(abs(s.gains[1].percent - 10) < 0.001)
    }

    @Test func weekStreakToleratesAnEmptyCurrentWeek() {
        // Weeks 10–8 ago, a gap, then last week and the week before.
        let dates = [10, 9, 8, 2, 1].map { cal.date(byAdding: .weekOfYear, value: -$0, to: now)! }
        let s = VanityStats.weekStreak(dates, now: now, calendar: cal)
        #expect(s == .init(longest: 3, current: 2))
        let stale = VanityStats.weekStreak([cal.date(byAdding: .weekOfYear, value: -3, to: now)!], now: now, calendar: cal)
        #expect(stale == .init(longest: 1, current: 0))
    }

    @Test func lastPRIsTheNewestRecord() throws {
        let ctx = try context()
        let old = log(ctx, "Squat", daysAgo: 20, weight: 300, reps: 5)
        let new = log(ctx, "Bench Press", daysAgo: 3, weight: 225, reps: 5)
        for w in [old, new] {
            let we = w.ordered[0], set = we.completedSets[0]
            ctx.insert(PersonalRecord(exercise: we.exercise!, set: set, kind: .e1RM, value: set.e1RM))
        }
        let pr = try #require(try stats(ctx).lastPR)
        #expect(pr.exercise == "Bench Press")
        #expect(pr.weight == 225 && pr.reps == 5)
    }
}
