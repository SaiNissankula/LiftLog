import Foundation

/// The one list of muscle groups. Every app tags exercises from it, so programs can count sets
/// per muscle, warn about overlap and exclude a muscle while it heals.
public nonisolated enum Muscles: Sendable {
    public static let all = ["Chest", "Back", "Shoulders", "Biceps", "Triceps", "Forearms", "Quads",
                             "Hamstrings", "Glutes", "Calves", "Abs", "Other"]

    /// A muscle group from an exercise's name, or "Other" when the name doesn't say.
    /// The first match wins, so the more specific keys come first.
    public static func guess(_ name: String) -> String {
        let n = " " + name.lowercased() + " "
        let table: [(String, [String])] = [
            ("Calves", ["calf"]),
            ("Forearms", ["carry", "farmer", "wrist"]),
            ("Abs", ["crunch", "plank", "ab ", "abs", "leg raise", "sit up", "sit-up", "core"]),
            ("Glutes", ["hip thrust", "glute"]),
            ("Hamstrings", ["deadlift", "rdl", "leg curl", "hamstring", "good morning"]),
            ("Quads", ["squat", "leg press", "lunge", "leg extension", "step up"]),
            ("Triceps", ["tricep", "pushdown", "skull", "dip"]),
            ("Biceps", ["curl"]),
            ("Back", ["row", "pull", "lat ", "pulldown", "chin", "shrug"]),
            ("Shoulders", ["shoulder", "lateral", "overhead", "military", "face pull", "arnold", "raise"]),
            ("Chest", ["bench", "chest", "fly", "push up", "push-up", "pec", "incline", " incl ", "decline"]),
            // A press that isn't a bench, leg or chest press is overhead work.
            ("Shoulders", ["press"]),
        ]
        for (m, keys) in table where keys.contains(where: n.contains) { return m }
        return "Other"
    }

    /// Tags that aren't on the list, such as "Core" from an older build, mapped onto it.
    public static func normalized(_ muscle: String) -> String {
        if all.contains(muscle) { return muscle }
        switch muscle.lowercased() {
        case "core", "abdominals", "obliques": return "Abs"
        case "lats", "upper back", "lower back", "traps": return "Back"
        case "delts", "deltoids": return "Shoulders"
        case "quadriceps": return "Quads"
        default: return all.first { $0.lowercased() == muscle.lowercased() } ?? "Other"
        }
    }
}
