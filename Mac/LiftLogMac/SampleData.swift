#if DEBUG
import AppKit
import CoreData
import Foundation
import LiftLogKit
import SwiftData

/// `-sample` fills an empty store with a routine and a finished workout, for screenshots.
enum SampleData {
    static func loadIfRequested(_ context: ModelContext) {
        // Never with iCloud on: sample routines would sync to the phone.
        guard !CloudSync.enabled, CommandLine.arguments.contains("-sample"),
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
        let lower = Routine(name: "Lower A")
        context.insert(lower)
        for (name, sets) in [("Squat", 4), ("Romanian Deadlift", 3), ("Leg Extension", 3)] {
            if let e = ex(name) { lower.insert(e, in: context).targetSets = sets }
        }
        let program = Program.make(named: "Upper / Lower", in: context)
        for r in [upper, lower, nil, upper, lower, nil] as [Routine?] { program.insert(r, at: nil, in: context) }
        program.activate(in: context)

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
        context.saveOrReport()
    }
}

/// `-syncReport` prints what's in the store every 10 s for a minute, then quits. For checking
/// iCloud sync from the command line, since the sandboxed store can't be read from outside.
enum SyncReport {
    nonisolated(unsafe) private static var observer: NSObjectProtocol?
    static func scheduleIfRequested(_ context: ModelContext) {
        guard CommandLine.arguments.contains("-syncReport") else { return }
        setvbuf(stdout, nil, _IOLBF, 0)
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { note in
            guard let e = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event else { return }
            let kind = ["setup", "import", "export"][min(e.type.rawValue, 2)]
            print("EVENT \(kind) done=\(e.endDate != nil) ok=\(e.succeeded) error=\(e.error.map { "\($0)" } ?? "none")")
        }
        // `-syncProbe add|remove` writes or deletes a "Mac sync test" routine, to check Mac → phone.
        if let i = CommandLine.arguments.firstIndex(of: "-syncProbe"), i + 1 < CommandLine.arguments.count {
            let name = "Mac sync test"
            let existing = (try? context.fetch(FetchDescriptor<Routine>(predicate: #Predicate { $0.name == name }))) ?? []
            if CommandLine.arguments[i + 1] == "add", existing.isEmpty {
                let r = Routine(name: name)
                context.insert(r)
                if let ex = try? context.fetch(FetchDescriptor<Exercise>()).first { r.insert(ex, in: context) }
            } else if CommandLine.arguments[i + 1] == "remove" {
                existing.forEach { context.delete($0) }
            }
            context.saveOrReport()
        }
        Task { @MainActor in
            for tick in 1...6 {
                try? await Task.sleep(for: .seconds(10))
                let w = (try? context.fetchCount(FetchDescriptor<Workout>())) ?? -1
                let e = (try? context.fetchCount(FetchDescriptor<Exercise>())) ?? -1
                let r = (try? context.fetch(FetchDescriptor<Routine>())) ?? []
                let names = ((try? context.fetch(FetchDescriptor<Exercise>())) ?? []).map(\.name)
                let dupes = Dictionary(grouping: names, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted()
                print("SYNC \(tick * 10)s dupes=\(dupes) workouts=\(w) exercises=\(e) routines=\(r.map(\.name))")
            }
            NSApp.terminate(nil)
        }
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
