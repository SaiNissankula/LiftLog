#if DEBUG
import Foundation
import SwiftData

/// `-sample` fills a throwaway in-memory store with about 30 weeks of training, for the simulator
/// and screenshots. Never touches iCloud.
enum TVSampleData {
    static func loadIfRequested(_ context: ModelContext) {
        guard CommandLine.arguments.contains("-sample") else { return }
        load(into: context)
    }

    static func load(into context: ModelContext, now: Date = Date()) {
        let cal = Calendar.current
        // name, start e1RM-ish working weight, weekly gain, reps
        let lifts: [(String, Double, Double, Int)] = [
            ("Back Squat", 275, 4, 5), ("Bench Press", 185, 1.5, 5), ("Romanian Deadlift", 185, 4.5, 8),
            ("Overhead Press", 105, 1.2, 6), ("Barbell Row", 145, 2, 8), ("Incline Dumbbell Press", 55, 0.6, 10),
        ]
        var exercises: [String: Exercise] = [:]
        for (name, _, _, _) in lifts {
            let e = Exercise(name: name, equipment: .barbell, primary: ["Chest"])
            context.insert(e)
            exercises[name] = e
        }
        let days: [[String]] = [
            ["Back Squat", "Romanian Deadlift", "Barbell Row"],
            ["Bench Press", "Overhead Press", "Incline Dumbbell Press"],
            ["Bench Press", "Back Squat", "Barbell Row"],
        ]
        let weeks = 30
        for week in 0..<weeks where week != 6 && week != 7 {   // a two-week break once
            for (i, plan) in days.enumerated() {
                let daysAgo = (weeks - 1 - week) * 7 + (6 - i * 2)
                guard daysAgo >= 1, let start = cal.date(byAdding: .day, value: -daysAgo, to: now) else { continue }
                let w = Workout(name: ["Lower A", "Push A", "Full B"][i])
                w.startedAt = start
                w.endedAt = start.addingTimeInterval(65 * 60)
                context.insert(w)
                for (order, name) in plan.enumerated() {
                    let lift = lifts.first { $0.0 == name }!
                    let we = WorkoutExercise(exercise: exercises[name]!, order: order)
                    we.workout = w
                    context.insert(we)
                    let weight = (lift.1 + lift.2 * Double(week) / 2.5 * 2.5).rounded()
                    for n in 0..<3 {
                        let s = SetEntry(index: n, weight: weight, reps: lift.3)
                        s.completedAt = start.addingTimeInterval(Double(order * 3 + n) * 180)
                        s.workoutExercise = we
                        context.insert(s)
                        if week == weeks - 1, n == 2, name == "Bench Press" {
                            context.insert(PersonalRecord(exercise: exercises[name]!, set: s, kind: .e1RM, value: s.e1RM))
                        }
                    }
                }
            }
        }
        try? context.save()
    }
}
#endif
