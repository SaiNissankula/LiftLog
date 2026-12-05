#if DEBUG
import Foundation
import SwiftData

/// Launch with `-demo` to get three weeks of fake history and a workout in progress.
/// Debug builds only; used to check layouts in the simulator.
enum DemoData {
    static func loadIfRequested(_ context: ModelContext, session: WorkoutSession) {
        guard ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<Workout>())) ?? 0
        guard existing == 0 else { return }
        let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        func ex(_ n: String) -> Exercise { all.first { $0.name == n }! }

        let routine = Routine(name: "Push A")
        context.insert(routine)
        for (i, (name, sets, lo, hi, rest)) in [("Bench Press", 3, 5, 5, 180), ("Overhead Press", 3, 6, 8, 150),
                                                ("Triceps Pushdown", 3, 10, 12, 60), ("Lateral Raise", 3, 12, 15, 60)].enumerated() {
            let item = RoutineExercise(exercise: ex(name), order: i)
            item.targetSets = sets; item.repLow = lo; item.repHigh = hi; item.restSeconds = rest
            item.targetRPE = i == 0 ? 8 : nil
            if i >= 2 { item.supersetGroup = 1 }
            item.routine = routine
            context.insert(item)
        }

        let base: [String: Double] = ["Bench Press": 185, "Overhead Press": 105, "Triceps Pushdown": 50, "Lateral Raise": 20]
        for week in 0..<4 {
            let w = Workout(name: "Push A", routine: routine)
            w.startedAt = Calendar.current.date(byAdding: .day, value: -7 * (4 - week), to: Date())!
            w.endedAt = w.startedAt.addingTimeInterval(55 * 60)
            context.insert(w)
            for (i, name) in ["Bench Press", "Overhead Press", "Triceps Pushdown", "Lateral Raise"].enumerated() {
                let we = WorkoutExercise(exercise: ex(name), order: i)
                we.workout = w
                context.insert(we)
                for s in 0..<3 {
                    let weight = (base[name] ?? 50) + Double(week) * (name == "Bench Press" ? 5 : 2.5)
                    let set = SetEntry(index: s, weight: weight, reps: name == "Bench Press" ? 5 : 10 - s,
                                       rpe: name == "Bench Press" ? 7 + Double(s) * 0.5 : nil)
                    set.completedAt = w.startedAt.addingTimeInterval(Double(i * 600 + s * 180))
                    set.workoutExercise = we
                    context.insert(set)
                }
            }
        }
        try? context.save()
        session.start(routine: routine)
    }
}
#endif
