#if DEBUG
import AppKit
import Foundation
import LiftLogKit
import SwiftData

/// `-sample` fills an empty store with a routine and a finished workout, for screenshots.
enum SampleData {
    static func loadIfRequested(_ context: ModelContext) {
        guard CommandLine.arguments.contains("-sample"),
              (try? context.fetchCount(FetchDescriptor<Routine>())) == 0 else { return }
        let library = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        func ex(_ name: String) -> Exercise? { library.first { $0.name == name } }

        let upper = Routine(name: "Upper A")
        upper.notes = "Heavy press, then a row and arm superset."
        context.insert(upper)
        let plan: [(String, Int, Int, Int, Int)] = [
            ("Overhead Press", 4, 4, 6, 180), ("Incline Dumbbell Press", 3, 8, 10, 120),
            ("Barbell Row", 3, 8, 10, 90), ("Dumbbell Curl", 3, 10, 12, 60), ("Triceps Pushdown", 3, 10, 12, 60),
        ]
        for (name, sets, lo, hi, rest) in plan {
            guard let e = ex(name) else { continue }
            let item = upper.insert(e, in: context)
            item.targetSets = sets; item.repLow = lo; item.repHigh = hi; item.restSeconds = rest
        }
        if upper.orderedItems.count >= 5 { upper.toggleSuperset(upper.orderedItems[3]) }
        context.insert(Routine(name: "Lower A"))

        if let ohp = ex("Overhead Press") {
            let w = Workout(name: "Upper A", routine: upper)
            w.startedAt = Calendar.current.date(byAdding: .day, value: -2, to: Date())!
            w.endedAt = w.startedAt.addingTimeInterval(62 * 60)
            context.insert(w)
            let we = WorkoutExercise(exercise: ohp, order: 0)
            we.workout = w
            context.insert(we)
            for (i, (weight, reps)) in [(95.0, 5), (135.0, 5), (135.0, 5), (140.0, 4)].enumerated() {
                let s = SetEntry(index: i, kind: i == 0 ? .warmup : .working, weight: weight, reps: reps)
                s.completedAt = w.startedAt.addingTimeInterval(Double(i) * 180)
                s.workoutExercise = we
                context.insert(s)
            }
        }
        try? context.save()
    }
}

/// `-snapshot <path>` saves the main window as a PNG a few seconds after launch, then quits.
/// Draws the window's own views, so it needs no Screen Recording permission.
enum WindowSnapshot {
    static func scheduleIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "-snapshot"), i + 1 < args.count else { return }
        let path = args[i + 1]
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            guard let view = (NSApp.windows.first(where: { $0.isVisible }) ?? NSApp.windows.first)?.contentView?.superview,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { NSApp.terminate(nil); return }
            view.cacheDisplay(in: view.bounds, to: rep)
            // Sandboxed: a bare file name lands in the app container's tmp folder.
            let url = path.hasPrefix("/") ? URL(fileURLWithPath: path) : FileManager.default.temporaryDirectory.appending(path: path)
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print("SNAPSHOT \(url.path)")
            NSApp.terminate(nil)
        }
    }
}
#endif
