#if DEBUG
import Foundation
import SwiftData

/// Simulator checks of the standalone screens (#26). Watch simulator launches drop arguments and
/// environment, so the trigger is a file: `Documents/demo` in the app's data container. Any
/// contents fill the watch's store with a routine and last week's session; `set`, `rest`, `done`
/// or `summary` also starts a workout and moves it to that screen. The file is read once.
enum WatchDemo {
    static func loadIfRequested(_ model: WatchModel) {
        let file = URL.documentsDirectory.appending(path: "demo")
        guard let raw = try? String(contentsOf: file, encoding: .utf8), let local = model.local else { return }
        try? FileManager.default.removeItem(at: file)
        let screen = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        seed(local)
        guard screen != "idle", !local.isActive else { return }
        model.startLocal()
        if screen == "rest" || screen == "done" || screen == "summary" {
            model.send(.tick)
        }
        if screen == "done" || screen == "summary" {
            while local.tickTarget != nil { local.stopRest(); local.tick() }
        }
        if screen == "summary" { model.finishLocal() }
    }

    /// A "Pull A" routine (row, pulldown, curl, 3 sets each) and last week's session at 135 × 8.
    static func seed(_ local: WatchWorkout) {
        let context = local.context
        if local.routines.isEmpty {
            SeedData.seedIfNeeded(context)
            let library = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
            let r = Routine(name: "Pull A")
            context.insert(r)
            for name in ["Barbell Row", "Lat Pulldown", "Barbell Curl"] {
                if let e = library.first(where: { $0.name.localizedCaseInsensitiveContains(name) }) {
                    r.insert(e, in: context).targetSets = 3
                }
            }
            let last = WorkoutEngine.start(routine: r, in: context)
            last.startedAt = Date(timeIntervalSinceNow: -7 * 86_400)
            for we in last.ordered {
                for s in we.orderedSets {
                    s.weight = 135
                    s.reps = 8
                    _ = WorkoutEngine.tick(s, now: last.startedAt)
                }
            }
            WorkoutEngine.finish(last, countsForProgram: true, in: context, now: last.startedAt.addingTimeInterval(3000))
            context.saveOrReport()
            local.stopRest()
        }
    }
}
#endif
