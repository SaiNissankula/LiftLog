import Foundation
import SwiftData

public enum SeedData {
    /// Inserts the built-in exercise library once.
    public static func seedIfNeeded(_ context: ModelContext) {
        let count = (try? context.fetchCount(FetchDescriptor<Exercise>())) ?? 0
        guard count == 0 else { upgrade(context); return }
        let bar = Units.current.defaultBar
        let list: [(String, Equipment, [String], [String], Bool, Int)] = [
            // name, equipment, primary, secondary, uses bar, rest
            ("Bench Press", .barbell, ["Chest"], ["Triceps", "Shoulders"], true, 180),
            ("Incline Bench Press", .barbell, ["Chest"], ["Shoulders", "Triceps"], true, 150),
            ("Squat", .barbell, ["Quads"], ["Glutes", "Hamstrings"], true, 180),
            ("Front Squat", .barbell, ["Quads"], ["Glutes"], true, 180),
            ("Deadlift", .barbell, ["Hamstrings"], ["Glutes", "Back"], true, 180),
            ("Romanian Deadlift", .barbell, ["Hamstrings"], ["Glutes"], true, 150),
            ("Overhead Press", .barbell, ["Shoulders"], ["Triceps"], true, 150),
            ("Barbell Row", .barbell, ["Back"], ["Biceps"], true, 120),
            ("Hip Thrust", .barbell, ["Glutes"], ["Hamstrings"], true, 120),
            ("Barbell Curl", .barbell, ["Biceps"], [], true, 90),
            ("Dumbbell Bench Press", .dumbbell, ["Chest"], ["Triceps"], false, 120),
            ("Incline Dumbbell Press", .dumbbell, ["Chest"], ["Shoulders"], false, 120),
            ("Dumbbell Shoulder Press", .dumbbell, ["Shoulders"], ["Triceps"], false, 120),
            ("Lateral Raise", .dumbbell, ["Shoulders"], [], false, 60),
            ("Dumbbell Row", .dumbbell, ["Back"], ["Biceps"], false, 90),
            ("Dumbbell Curl", .dumbbell, ["Biceps"], [], false, 60),
            ("Hammer Curl", .dumbbell, ["Biceps"], ["Forearms"], false, 60),
            ("Bulgarian Split Squat", .dumbbell, ["Quads"], ["Glutes"], false, 90),
            ("Dumbbell Fly", .dumbbell, ["Chest"], [], false, 60),
            ("Leg Press", .machine, ["Quads"], ["Glutes"], false, 120),
            ("Leg Extension", .machine, ["Quads"], [], false, 60),
            ("Leg Curl", .machine, ["Hamstrings"], [], false, 60),
            ("Calf Raise", .machine, ["Calves"], [], false, 60),
            ("Chest Press Machine", .machine, ["Chest"], ["Triceps"], false, 90),
            ("Hack Squat", .machine, ["Quads"], ["Glutes"], false, 120),
            ("Pec Deck", .machine, ["Chest"], [], false, 60),
            ("Lat Pulldown", .cable, ["Back"], ["Biceps"], false, 90),
            ("Seated Cable Row", .cable, ["Back"], ["Biceps"], false, 90),
            ("Triceps Pushdown", .cable, ["Triceps"], [], false, 60),
            ("Overhead Triceps Extension", .cable, ["Triceps"], [], false, 60),
            ("Face Pull", .cable, ["Shoulders"], ["Back"], false, 60),
            ("Cable Fly", .cable, ["Chest"], [], false, 60),
            ("Cable Curl", .cable, ["Biceps"], [], false, 60),
            ("Pull Up", .bodyweight, ["Back"], ["Biceps"], false, 120),
            ("Chin Up", .bodyweight, ["Back"], ["Biceps"], false, 120),
            ("Dip", .bodyweight, ["Chest"], ["Triceps"], false, 120),
            ("Push Up", .bodyweight, ["Chest"], ["Triceps"], false, 60),
            ("Hanging Leg Raise", .bodyweight, ["Abs"], [], false, 60),
            ("Plank", .bodyweight, ["Abs"], [], false, 60),
        ]
        for (name, eq, primary, secondary, usesBar, rest) in list {
            let e = Exercise(name: name, equipment: eq, primary: primary, secondary: secondary,
                             barWeight: usesBar ? bar : 0, rest: rest)
            e.seedKey = key(name)
            context.insert(e)
        }
        context.saveOrReport()
        UserDefaults.standard.set(0, forKey: "seedVersion")
        upgrade(context)
    }

    /// Library additions after v1, applied once to existing installs too.
    public static func upgrade(_ context: ModelContext) {
        let version = UserDefaults.standard.integer(forKey: "seedVersion")
        guard version < 4 else { return }
        let library = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        func named(_ n: String) -> Exercise? { library.first { $0.name.lowercased() == n.lowercased() && !$0.isCustom } }

        // v2: plate-loaded machines, single-bell dumbbell work, kettlebells and carries.
        for n in ["Leg Press", "Hack Squat"] { named(n)?.plateLoaded = true }
        if version < 2 { named("Dumbbell Row")?.singleBell = true }
        let added: [(String, Equipment, [String], [String], Int, Bool, Tracking)] = [
            // name, equipment, primary, secondary, rest, single bell, tracking
            ("Kettlebell Swing", .kettlebell, ["Glutes"], ["Hamstrings"], 90, true, .reps),
            ("Goblet Squat", .kettlebell, ["Quads"], ["Glutes"], 90, true, .reps),
            ("Kettlebell Clean and Press", .kettlebell, ["Shoulders"], ["Glutes"], 90, true, .reps),
            ("Turkish Get Up", .kettlebell, ["Shoulders"], ["Abs"], 90, true, .reps),
            ("Double Kettlebell Front Squat", .kettlebell, ["Quads"], ["Glutes"], 120, false, .reps),
            ("Single-Arm Dumbbell Press", .dumbbell, ["Shoulders"], ["Abs"], 90, true, .reps),
            ("Farmer's Carry", .dumbbell, ["Forearms"], ["Back", "Abs"], 90, false, .distance),
            ("Suitcase Carry", .dumbbell, ["Abs"], ["Forearms"], 90, true, .distance),
            ("Kettlebell Farmer's Carry", .kettlebell, ["Forearms"], ["Back", "Abs"], 90, false, .distance),
            ("Kettlebell Suitcase Carry", .kettlebell, ["Abs"], ["Forearms"], 90, true, .distance),
        ]
        for (name, eq, primary, secondary, rest, single, tracking) in added where version < 2 && named(name) == nil {
            let e = Exercise(name: name, equipment: eq, primary: primary, secondary: secondary,
                             rest: rest, singleBell: single, tracking: tracking)
            e.seedKey = key(name)
            context.insert(e)
        }
        // v3: one side at a time, logged as left + right.
        if version < 3 {
            context.saveOrReport()
            let all = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
            let sided = ["Bulgarian Split Squat", "Dumbbell Row", "Single-Arm Dumbbell Press", "Suitcase Carry",
                         "Kettlebell Suitcase Carry", "Turkish Get Up", "Kettlebell Clean and Press"]
            for e in all where !e.isCustom && sided.contains(e.name) { e.unilateral = true }
        }
        // v4: one muscle list everywhere. Custom exercises left as "Other" (or tagged with a name
        // from an older Mac build) get a group from their name when it says one.
        if version < 4 { retagMuscles(context) }
        context.saveOrReport()
        UserDefaults.standard.set(4, forKey: "seedVersion")
    }

    /// The stable key for a built-in exercise: "Farmer's Carry" → "farmers-carry".
    public static func key(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "'", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
            .joined(separator: "-")
    }

    /// Built-ins from before `seedKey` get one from their name (#66).
    public static func assignSeedKeys(_ context: ModelContext) {
        let d = FetchDescriptor<Exercise>(predicate: #Predicate { $0.seedKey == nil && !$0.isCustom })
        for e in (try? context.fetch(d)) ?? [] { e.seedKey = key(e.name) }
    }

    /// Puts every exercise's muscles on `Muscles.all`, and fills "Other" from the name where it can.
    public static func retagMuscles(_ context: ModelContext) {
        for e in (try? context.fetch(FetchDescriptor<Exercise>())) ?? [] {
            var primary = e.primaryMuscles.map(Muscles.normalized)
            if primary.isEmpty || primary == ["Other"] {
                let g = Muscles.guess(e.name)
                if g != "Other" { primary = [g] } else if primary.isEmpty { primary = ["Other"] }
            }
            if primary != e.primaryMuscles { e.primaryMuscles = primary }
            let secondary = e.secondaryMuscles.map(Muscles.normalized).filter { $0 != "Other" }
            if secondary != e.secondaryMuscles { e.secondaryMuscles = secondary }
        }
    }
}
