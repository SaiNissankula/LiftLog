#if DEBUG
import Foundation
import SwiftData

/// Launch with `-demo` to get three weeks of fake history and a workout in progress.
/// Debug builds only; used to check layouts in the simulator.
enum DemoData {
    /// `-importCSV /path/file.csv`: runs the importer at launch and prints the result. Simulator checks only.
    static func importIfRequested(_ context: ModelContext) {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-importCSV"), i + 1 < args.count else { return }
        do {
            let p = try CSVImport.parse(try Data(contentsOf: URL(fileURLWithPath: args[i + 1])))
            let r = Importer.apply(p, fileUnit: p.fileUnit ?? Units.current, into: context)
            print("IMPORT \(p.source.rawValue): parsed \(p.workouts.count) workouts, \(p.setCount) sets, skipped \(p.skippedRows); imported \(r.workouts) workouts, \(r.sets) sets, \(r.newExercises) new exercises, \(r.duplicates) duplicates")
            for w in p.workouts {
                print("IMPORT  \(w.name) \(w.start) → \(Int(w.end.timeIntervalSince(w.start) / 60))m: " + w.exercises.map { "\($0.name)[\($0.sets.map { "\($0.kind.short)\(Units.format($0.weight))x\($0.reps)\($0.rpe.map { "@\($0)" } ?? "")" }.joined(separator: " "))]\($0.superset.map { " ss\($0)" } ?? "")" }.joined(separator: ", "))
            }
            for e in (try? context.fetch(FetchDescriptor<Exercise>())) ?? [] where !(e.workoutExercises ?? []).isEmpty {
                print("IMPORT  ex \(e.name) [\(e.equipmentLabel), \(e.tracking.rawValue)]: " + (e.workoutExercises ?? []).flatMap(\.completedSets).map(\.label).joined(separator: ", "))
            }
            let recs = (try? context.fetch(FetchDescriptor<PersonalRecord>())) ?? []
            print("IMPORT records: " + recs.map { "\($0.exercise?.name ?? "?") \($0.kind.rawValue) \(Units.format($0.value.rounded()))" }.sorted().joined(separator: "; "))
        } catch {
            print("IMPORT error: \(error.localizedDescription)")
        }
    }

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
        context.saveOrReport()
        for e in all { Records.rebuild(e, context: context) }
        context.saveOrReport()
        let args = ProcessInfo.processInfo.arguments
        let shot = args.firstIndex(of: "-shot").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        if shot == "home" { return }
        if shot == "program" || shot == "programEdit" || shot == "early" {
            // Push, Pull, Rest, Legs, Upper, Rest with Push and Pull done, Pull yesterday: rest is next.
            func make(_ name: String, _ lifts: [String]) -> Routine {
                let r = Routine(name: name)
                context.insert(r)
                for l in lifts { r.insert(ex(l), in: context) }
                return r
            }
            let pull = make("Pull A", ["Barbell Row", "Lat Pulldown", "Barbell Curl"])
            let legs = make("Legs A", ["Squat", "Romanian Deadlift", "Leg Extension", "Calf Raise"])
            let upper = make("Upper Pump", ["Incline Dumbbell Press", "Seated Cable Row", "Leg Press"])
            let p = Program.make(named: "PPL + Upper", in: context)
            for r in [routine, pull, nil, legs, upper, nil] {
                if let r { p.add(r, in: context) } else { p.addRest(in: context) }
            }
            p.activate(in: context, now: Calendar.current.date(byAdding: .day, value: -4, to: Date())!)
            for (r, slot, daysAgo) in [(routine, 0, 3), (pull, 1, 1)] {
                let w = Workout(name: r.name, routine: r)
                w.startedAt = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
                w.endedAt = w.startedAt.addingTimeInterval(50 * 60)
                w.programVersion = p.currentVersion
                w.programSlot = p.cycle[slot].order
                w.countsForProgram = true
                context.insert(w)
                for (i, item) in r.orderedItems.enumerated() {
                    let we = WorkoutExercise(exercise: item.exercise!, order: i)
                    we.workout = w
                    context.insert(we)
                    for k in 0..<3 {
                        let set = SetEntry(index: k, weight: 135, reps: 8)
                        set.completedAt = w.startedAt.addingTimeInterval(Double(i * 600 + k * 180))
                        set.workoutExercise = we
                        context.insert(set)
                    }
                }
            }
            context.saveOrReport()
            if shot == "early", let slot = p.nextWorkout, let r = slot.routine {
                session.start(routine: r, slot: slot)
                for s in (session.workout?.ordered.first?.orderedSets ?? []).prefix(3) { s.weight = 135; session.tick(s) }
                session.skipRest()
                session.finish()
            }
            return
        }
        if shot == "carry" || shot == "bells" || shot == "kb" || shot == "uni" {
            // Last week's bell and carry work, then a session that starts with them.
            let names = ["Farmer's Carry", "Dumbbell Row", "Goblet Squat", "Bulgarian Split Squat"]
            let past = Workout(name: "Pull B")
            past.startedAt = Calendar.current.date(byAdding: .day, value: -6, to: Date())!
            past.endedAt = past.startedAt.addingTimeInterval(50 * 60)
            context.insert(past)
            for (i, n) in names.enumerated() {
                let we = WorkoutExercise(exercise: ex(n), order: i)
                we.workout = past
                context.insert(we)
                let sided = ex(n).unilateral
                for k in 0..<(sided ? 6 : 3) {
                    let set = n == "Farmer's Carry"
                        ? SetEntry(index: k, weight: 70, distance: 40)
                        : SetEntry(index: k, weight: n == "Dumbbell Row" ? 75 : n == "Goblet Squat" ? 53 : 40, reps: 10)
                    if sided { set.side = k % 2 == 0 ? .left : .right }
                    set.completedAt = past.startedAt.addingTimeInterval(Double(i * 600 + k * 180))
                    set.workoutExercise = we
                    context.insert(set)
                }
            }
            context.saveOrReport()
            for n in names { Records.rebuild(ex(n), context: context) }
            session.startEmpty()
            let order = shot == "carry" ? names : shot == "kb" ? ["Goblet Squat", "Dumbbell Row", "Farmer's Carry"]
                : shot == "uni" ? ["Bulgarian Split Squat", "Dumbbell Row", "Goblet Squat"]
                : ["Dumbbell Row", "Farmer's Carry", "Goblet Squat"]
            session.add(exercises: order.map(ex))
            if let first = session.workout?.ordered.first, let s = first.orderedSets.first {
                s.amount += first.exercise?.tracking == .distance ? 10 : 0
                s.weight += 5
                session.tick(s)
            }
            session.contextExpanded = true
            return
        }
        session.start(routine: routine)
        let bench = session.workout?.ordered.first
        switch shot {
        case "rest":
            for s in (bench?.orderedSets ?? []).prefix(2) { session.tick(s) }
            session.contextExpanded = true
        case "picker":
            session.picking = true
        case "stack":
            if let tri = session.workout?.ordered.first(where: { $0.name == "Triceps Pushdown" }) {
                session.startNext(tri)
            }
        case "summary":
            for we in session.workout?.ordered ?? [] {
                for s in we.orderedSets { s.weight += 5; session.tick(s) }
            }
            session.skipRest()
            session.finish()
        default: break
        }
    }
}
#endif
