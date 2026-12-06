import Foundation
import SwiftData
@testable import LiftLog

/// A throwaway store per test, so tests never touch the app's real data.
enum TestStore {
    static func context() throws -> ModelContext {
        UserDefaults.standard.set("lb", forKey: "unit")
        for key in ["restEndsAt", "restStartedAt", "sideRest"] { UserDefaults.standard.removeObject(forKey: key) }
        let container = try LiftLogStore.container(cloud: false, inMemory: true)
        containers.append(container) // keep it alive for the test
        return ModelContext(container)
    }

    nonisolated(unsafe) private static var containers: [ModelContainer] = []

    @discardableResult
    static func exercise(_ name: String, _ eq: Equipment, in ctx: ModelContext, bar: Double = 0,
                         single: Bool = false, unilateral: Bool = false, tracking: Tracking = .reps,
                         plateLoaded: Bool = false) -> Exercise {
        let e = Exercise(name: name, equipment: eq, primary: ["Chest"], barWeight: bar, singleBell: single,
                         plateLoaded: plateLoaded, tracking: tracking, unilateral: unilateral)
        ctx.insert(e)
        return e
    }

    /// A finished workout with one exercise and the given sets, `daysAgo` in the past.
    @discardableResult
    static func history(_ ex: Exercise, sets: [(Double, Int)], daysAgo: Int = 7, in ctx: ModelContext) -> WorkoutExercise {
        let w = Workout(name: "Past")
        w.startedAt = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
        w.endedAt = w.startedAt.addingTimeInterval(3600)
        ctx.insert(w)
        let we = WorkoutExercise(exercise: ex, order: 0)
        we.workout = w
        ctx.insert(we)
        for (i, (weight, reps)) in sets.enumerated() {
            let s = SetEntry(index: i, weight: weight, reps: reps)
            s.completedAt = w.startedAt.addingTimeInterval(Double(i) * 120)
            s.workoutExercise = we
            ctx.insert(s)
        }
        try? ctx.save()
        return we
    }

    /// Lets the work tick() defers (PR check, save) run.
    static func settle() async {
        for _ in 0..<5 { await Task.yield() }
    }

    /// Waits for work the session defers to a later main-actor turn (PR checks, saves). A slow CI
    /// runner can need more than a few yields, so this polls for up to `timeout` instead.
    static func waitUntil(timeout: Duration = .seconds(3), _ condition: () -> Bool) async {
        let clock = ContinuousClock()
        let deadline = clock.now + timeout
        while !condition(), clock.now < deadline {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
