import Foundation
import SwiftData

/// Reads workout history exported from Strong or Hevy (CSV), and writes LiftLog's own export,
/// which uses Strong's layout so it opens in Strong, Hevy and spreadsheets.
nonisolated enum CSVImport {
    enum Source: String {
        case strong = "Strong"
        case hevy = "Hevy"
    }

    struct ParsedSet {
        var kind: SetKind
        var weight: Double
        var reps: Int
        var rpe: Double?
        /// Carries, in the file's distance unit. 0 for ordinary sets.
        var distance: Double = 0
    }

    /// The unit a file's distances are in, when it says so.
    enum DistanceUnit {
        case km, mi, m, yd
        var meters: Double {
            switch self {
            case .km: 1000
            case .mi: 1609.344
            case .m: 1
            case .yd: 0.9144
            }
        }
        static func from(_ header: String) -> DistanceUnit? {
            let h = header.lowercased()
            if h.contains("km") || h.contains("kilomet") { return .km }
            if h.contains("mi") { return .mi }
            if h.contains("yd") || h.contains("yard") { return .yd }
            if h.contains("(m)") || h.contains("meter") || h.contains("metre") || h.hasSuffix("_m") { return .m }
            return nil
        }
    }

    /// Weight × distance sets are carries. Distance with no weight is cardio unless the name says carry.
    static func isCarry(_ name: String) -> Bool {
        let n = name.lowercased()
        return ["carry", "farmer", "suitcase", "yoke", "walk"].contains(where: n.contains)
    }

    struct ParsedExercise {
        var name: String
        var notes: String = ""
        var superset: String?
        var sets: [ParsedSet] = []
        var isDistance: Bool { sets.contains { $0.distance > 0 && $0.reps == 0 } }
    }

    struct ParsedWorkout {
        var name: String
        var start: Date
        var end: Date
        var notes: String = ""
        var exercises: [ParsedExercise] = []
        var setCount: Int { exercises.reduce(0) { $0 + $1.sets.count } }
    }

    struct Parsed {
        var source: Source
        var workouts: [ParsedWorkout]
        /// The unit the file's weights are in, when the file says so. Strong exports don't.
        var fileUnit: WeightUnit?
        /// Rows with no weight and no reps (timed holds, cardio), which LiftLog doesn't log.
        var skippedRows: Int
        /// nil when the file doesn't say; resolved against the weight unit on import.
        var distanceUnit: DistanceUnit? = nil
        var setCount: Int { workouts.reduce(0) { $0 + $1.setCount } }
        var exerciseNames: Set<String> { Set(workouts.flatMap { $0.exercises.map(\.name) }) }
    }

    enum ImportError: LocalizedError {
        case unreadable, unknownFormat, empty
        var errorDescription: String? {
            switch self {
            case .unreadable: "That file couldn't be read as text."
            case .unknownFormat: "That doesn't look like a Strong or Hevy export. Export a CSV from Strong (Settings → Export data) or Hevy (Profile → Settings → Export & import data)."
            case .empty: "The file has no sets in it."
            }
        }
    }

    // MARK: Parse

    static func parse(_ data: Data) throws -> Parsed {
        guard var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw ImportError.unreadable
        }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }
        let firstLine = text.prefix { $0 != "\n" && $0 != "\r" }
        let delimiter: Character = firstLine.filter { $0 == ";" }.count > firstLine.filter { $0 == "," }.count ? ";" : ","
        let rows = rows(text, delimiter: delimiter)
        guard let header = rows.first else { throw ImportError.empty }
        let cols = header.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        let body = rows.dropFirst().filter { $0.count > 1 }
        let parsed: Parsed
        if cols.contains("exercise name") && cols.contains("set order") {
            parsed = strong(cols, Array(body))
        } else if cols.contains("set_index") && (cols.contains("exercise_title") || cols.contains("title")) {
            parsed = hevy(cols, Array(body))
        } else {
            throw ImportError.unknownFormat
        }
        guard parsed.setCount > 0 else { throw ImportError.empty }
        return parsed
    }

    private static func strong(_ cols: [String], _ rows: [[String]]) -> Parsed {
        let ix = index(cols)
        let weightCol = cols.firstIndex { $0.hasPrefix("weight") && !$0.contains("unit") }
        var fileUnit: WeightUnit?
        if let w = weightCol {
            if cols[w].contains("kg") { fileUnit = .kg } else if cols[w].contains("lb") { fileUnit = .lb }
        }
        let unitCol = ix["weight unit"]
        let distanceCol = cols.firstIndex { $0.hasPrefix("distance") && !$0.contains("unit") }
        var distanceUnit = distanceCol.flatMap { DistanceUnit.from(cols[$0]) }
        let distanceUnitCol = ix["distance unit"]
        var workouts: [ParsedWorkout] = []
        var byKey: [String: Int] = [:]
        var skipped = 0
        for r in rows {
            func v(_ k: String) -> String { ix[k].map { $0 < r.count ? r[$0] : "" } ?? "" }
            let order = v("set order").trimmingCharacters(in: .whitespaces)
            let exercise = v("exercise name").trimmingCharacters(in: .whitespaces)
            guard !exercise.isEmpty, let start = date(v("date")) else { continue }
            let kind: SetKind
            switch order.uppercased() {
            case "W": kind = .warmup
            case "D": kind = .drop
            case "F": kind = .failure
            default:
                guard Int(order) != nil else { continue } // "Rest Timer" and note rows
                kind = .working
            }
            let weight = number(weightCol.map { $0 < r.count ? r[$0] : "" } ?? "")
            let reps = Int(number(v("reps")))
            let distance = number(distanceCol.map { $0 < r.count ? r[$0] : "" } ?? "")
            let carry = distance > 0 && reps == 0 && (weight > 0 || isCarry(exercise))
            guard weight > 0 || reps > 0 || carry else { skipped += 1; continue }
            if distanceUnit == nil, carry, let u = distanceUnitCol, u < r.count { distanceUnit = DistanceUnit.from(r[u]) }
            if fileUnit == nil, let u = unitCol, u < r.count {
                fileUnit = r[u].lowercased().hasPrefix("kg") ? .kg : .lb
            }
            let key = "\(v("date"))|\(v("workout name"))"
            let wi: Int
            if let i = byKey[key] {
                wi = i
            } else {
                let secs = duration(v("duration"))
                workouts.append(ParsedWorkout(name: v("workout name").isEmpty ? "Workout" : v("workout name"),
                                              start: start, end: start.addingTimeInterval(secs > 0 ? secs : 3600),
                                              notes: v("workout notes")))
                wi = workouts.count - 1
                byKey[key] = wi
            }
            var exs = workouts[wi].exercises
            if exs.last?.name != exercise { exs.append(ParsedExercise(name: exercise)) }
            let note = v("notes")
            if !note.isEmpty, exs[exs.count - 1].notes.isEmpty { exs[exs.count - 1].notes = note }
            let rpe = number(v("rpe"))
            exs[exs.count - 1].sets.append(ParsedSet(kind: kind, weight: weight, reps: reps, rpe: rpe > 0 ? rpe : nil,
                                                     distance: carry ? distance : 0))
            workouts[wi].exercises = exs
        }
        return Parsed(source: .strong, workouts: workouts, fileUnit: fileUnit, skippedRows: skipped,
                      distanceUnit: distanceUnit)
    }

    private static func hevy(_ cols: [String], _ rows: [[String]]) -> Parsed {
        let ix = index(cols)
        let exerciseKey = ix["exercise_title"] != nil ? "exercise_title" : "title"
        let workoutKey = exerciseKey == "title" ? "workout_title" : "title"
        let fileUnit: WeightUnit = ix["weight_kg"] != nil ? .kg : .lb
        let weightKey = fileUnit == .kg ? "weight_kg" : "weight_lbs"
        let distanceKey = ["distance_km", "distance_miles", "distance_meters", "distance_m", "distance"]
            .first { ix[$0] != nil }
        let distanceUnit: DistanceUnit? = distanceKey.flatMap {
            $0 == "distance_miles" ? .mi : $0 == "distance" ? nil : DistanceUnit.from($0)
        }
        var workouts: [ParsedWorkout] = []
        var byKey: [String: Int] = [:]
        var skipped = 0
        for r in rows {
            func v(_ k: String) -> String { ix[k].map { $0 < r.count ? r[$0] : "" } ?? "" }
            let exercise = v(exerciseKey).trimmingCharacters(in: .whitespaces)
            guard !exercise.isEmpty, let start = date(v("start_time")) else { continue }
            let weight = number(v(weightKey))
            let reps = Int(number(v("reps")))
            let distance = distanceKey.map { number(v($0)) } ?? 0
            let carry = distance > 0 && reps == 0 && (weight > 0 || isCarry(exercise))
            guard weight > 0 || reps > 0 || carry else { skipped += 1; continue }
            let kind: SetKind = switch v("set_type").lowercased() {
            case "warmup": .warmup
            case "dropset", "drop": .drop
            case "failure": .failure
            default: .working
            }
            let key = "\(v("start_time"))|\(v(workoutKey))"
            let wi: Int
            if let i = byKey[key] {
                wi = i
            } else {
                let end = date(v("end_time")) ?? start.addingTimeInterval(3600)
                workouts.append(ParsedWorkout(name: v(workoutKey).isEmpty ? "Workout" : v(workoutKey),
                                              start: start, end: max(end, start), notes: v("description")))
                wi = workouts.count - 1
                byKey[key] = wi
            }
            var exs = workouts[wi].exercises
            if exs.last?.name != exercise || v("set_index") == "0" && !(exs.last?.sets.isEmpty ?? true) {
                let ss = v("superset_id")
                exs.append(ParsedExercise(name: exercise, notes: v("exercise_notes"), superset: ss.isEmpty ? nil : ss))
            }
            let rpe = number(v("rpe"))
            exs[exs.count - 1].sets.append(ParsedSet(kind: kind, weight: weight, reps: reps, rpe: rpe > 0 ? rpe : nil,
                                                     distance: carry ? distance : 0))
            workouts[wi].exercises = exs
        }
        return Parsed(source: .hevy, workouts: workouts, fileUnit: fileUnit, skippedRows: skipped,
                      distanceUnit: distanceUnit)
    }

    // MARK: Helpers

    /// RFC 4180 rows: quoted fields may hold the delimiter, quotes ("") and line breaks.
    static func rows(_ text: String, delimiter: Character) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        var it = text.makeIterator()
        var pending: Character?
        while let c = pending ?? it.next() {
            pending = nil
            if quoted {
                if c == "\"" {
                    if let n = it.next() {
                        if n == "\"" { field.append("\"") } else { quoted = false; pending = n }
                    } else { quoted = false }
                } else { field.append(c) }
            } else if c == "\"" {
                quoted = true
            } else if c == delimiter {
                row.append(field); field = ""
            } else if c == "\n" || c == "\r" || c == "\r\n" {
                row.append(field); field = ""
                if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                row = []
            } else {
                field.append(c)
            }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        return rows
    }

    private static func index(_ cols: [String]) -> [String: Int] {
        var d: [String: Int] = [:]
        for (i, c) in cols.enumerated() where d[c] == nil { d[c] = i }
        return d
    }

    static func number(_ s: String) -> Double {
        let t = s.trimmingCharacters(in: .whitespaces)
        if let d = Double(t) { return d }
        // Some locales write 62,5 for 62.5.
        return Double(t.replacingOccurrences(of: ",", with: ".")) ?? 0
    }

    private static let formatters: [DateFormatter] = [
        "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm", "d MMM yyyy, HH:mm", "d MMM yyyy HH:mm",
        "MMM d, yyyy, h:mm a", "MM/dd/yyyy HH:mm", "dd/MM/yyyy HH:mm", "yyyy-MM-dd'T'HH:mm:ss",
    ].map {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = $0
        return f
    }

    static func date(_ s: String) -> Date? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return nil }
        if let d = try? Date(t, strategy: .iso8601) { return d }
        for f in formatters { if let d = f.date(from: t) { return d } }
        return nil
    }

    /// Strong writes "1h 5m", "45m" or "50s"; also accepts plain seconds.
    static func duration(_ s: String) -> TimeInterval {
        let t = s.lowercased().trimmingCharacters(in: .whitespaces)
        if let n = Double(t) { return n }
        var total: TimeInterval = 0
        var num = ""
        for c in t {
            if c.isNumber || c == "." { num.append(c); continue }
            let n = Double(num) ?? 0
            switch c {
            case "h": total += n * 3600
            case "m": total += n * 60
            case "s": total += n
            default: break
            }
            if "hms".contains(c) { num = "" }
        }
        return total
    }

    /// "Bench Press (Barbell)" → ("Bench Press", .barbell)
    static func split(_ name: String) -> (base: String, equipment: Equipment?) {
        guard name.hasSuffix(")"), let open = name.lastIndex(of: "(") else { return (name, nil) }
        let inner = name[name.index(after: open)..<name.index(before: name.endIndex)].lowercased()
        let base = name[..<open].trimmingCharacters(in: .whitespaces)
        let eq: Equipment? = switch inner {
        case "barbell", "ez bar", "trap bar", "smith machine": .barbell
        case "dumbbell": .dumbbell
        case "kettlebell": .kettlebell
        case "machine", "plate loaded": .machine
        case "cable", "band", "resistance band": .cable
        case "bodyweight", "weighted", "assisted": .bodyweight
        default: nil
        }
        return (base, eq)
    }

    static func guessMuscle(_ name: String) -> String {
        let n = name.lowercased()
        let table: [(String, [String])] = [
            ("Calves", ["calf"]),
            ("Forearms", ["carry", "farmer", "wrist"]),
            ("Abs", ["crunch", "plank", "ab ", "abs", "leg raise", "sit up", "sit-up"]),
            ("Glutes", ["hip thrust", "glute"]),
            ("Hamstrings", ["deadlift", "rdl", "leg curl", "hamstring", "good morning"]),
            ("Quads", ["squat", "leg press", "lunge", "leg extension", "step up"]),
            ("Triceps", ["tricep", "pushdown", "skull", "dip"]),
            ("Biceps", ["curl"]),
            ("Back", ["row", "pull", "lat ", "pulldown", "chin", "shrug"]),
            ("Shoulders", ["shoulder", "lateral", "overhead", "military", "face pull", "arnold", "raise"]),
            ("Chest", ["bench", "chest", "fly", "push up", "push-up", "pec"]),
        ]
        for (m, keys) in table where keys.contains(where: n.contains) { return m }
        return "Other"
    }
}

// MARK: - Writing to the store

struct ImportResult {
    var workouts = 0
    var sets = 0
    var duplicates = 0
    var newExercises = 0
}

@MainActor
enum Importer {
    /// Adds the parsed history. Workouts already in LiftLog (same start time) are skipped,
    /// so importing the same file twice is safe.
    static func apply(_ parsed: CSVImport.Parsed, fileUnit: WeightUnit, into context: ModelContext) -> ImportResult {
        var result = ImportResult()
        let existing = (try? context.fetch(FetchDescriptor<Workout>())) ?? []
        let starts = Set(existing.map { Int($0.startedAt.timeIntervalSince1970 / 60) })
        var library = (try? context.fetch(FetchDescriptor<Exercise>())) ?? []
        let target = Units.current
        let factor: Double = fileUnit == target ? 1 : (fileUnit == .kg ? 2.2046226 : 1 / 2.2046226)
        // Object identity, not persistentModelID: new exercises get a new ID when saved.
        var touched: [Exercise] = []
        let toLocal = target == .lb ? CSVImport.DistanceUnit.yd.meters : CSVImport.DistanceUnit.m.meters
        /// Strong doesn't label distances. Small numbers are km or miles; big ones meters or yards.
        func meters(_ d: Double) -> Double {
            if let u = parsed.distanceUnit { return d * u.meters }
            let metric = fileUnit == .kg
            return d * (d <= 10 ? (metric ? 1000 : 1609.344) : (metric ? 1 : 0.9144))
        }

        for pw in parsed.workouts {
            let minute = Int(pw.start.timeIntervalSince1970 / 60)
            if starts.contains(minute) || starts.contains(minute - 1) || starts.contains(minute + 1) {
                result.duplicates += 1
                continue
            }
            let w = Workout(name: pw.name)
            w.startedAt = pw.start
            w.endedAt = pw.end
            w.notes = pw.notes
            context.insert(w)
            var groups: [String: Int] = [:]
            let span = max(pw.end.timeIntervalSince(pw.start), 60)
            let step = span / Double(max(pw.setCount, 1))
            var setNo = 0
            for (order, pe) in pw.exercises.enumerated() {
                let ex = match(pe.name, in: &library, context: context, created: &result.newExercises,
                               distance: pe.isDistance)
                if !touched.contains(where: { $0 === ex }) { touched.append(ex) }
                let we = WorkoutExercise(exercise: ex, order: order)
                we.notes = pe.notes
                if let ss = pe.superset {
                    if groups[ss] == nil { groups[ss] = groups.count + 1 }
                    we.supersetGroup = groups[ss]
                }
                we.workout = w
                context.insert(we)
                for (i, ps) in pe.sets.enumerated() {
                    let weight = factor == 1 ? ps.weight : Units.round(ps.weight * factor, to: 0.25)
                    let s = SetEntry(index: i, kind: ps.kind, weight: weight, reps: ps.reps, rpe: ps.rpe)
                    if ps.distance > 0 { s.distance = (meters(ps.distance) / toLocal).rounded() }
                    setNo += 1
                    s.completedAt = pw.start.addingTimeInterval(step * Double(setNo))
                    s.workoutExercise = we
                    context.insert(s)
                    result.sets += 1
                }
            }
            result.workouts += 1
        }
        try? context.save()
        for ex in touched { Records.rebuild(ex, context: context) }
        try? context.save()
        return result
    }

    private static func match(_ name: String, in library: inout [Exercise], context: ModelContext,
                              created: inout Int, distance: Bool) -> Exercise {
        let key = name.lowercased()
        if let ex = library.first(where: { $0.name.lowercased() == key }) { return ex }
        let (base, eq) = CSVImport.split(name)
        let baseKey = base.lowercased()
        if let ex = library.first(where: { $0.name.lowercased() == baseKey && (eq == nil || $0.equipment == eq) }) {
            return ex
        }
        let equipment = eq ?? .other
        let ex = Exercise(name: name, equipment: equipment, primary: [CSVImport.guessMuscle(base)],
                          barWeight: equipment == .barbell ? Units.current.defaultBar : 0,
                          rest: equipment == .barbell ? 150 : 90, isCustom: true,
                          singleBell: equipment.isHandWeight && ["single", "one arm", "one-arm", "suitcase"]
                              .contains(where: base.lowercased().contains),
                          tracking: distance ? .distance : .reps)
        context.insert(ex)
        library.append(ex)
        created += 1
        return ex
    }
}

/// Personal records rebuilt from history: one per kind per workout, whenever that workout beat
/// everything before it. Used after an import, when history arrives out of order.
@MainActor
enum Records {
    static func rebuild(_ ex: Exercise, context: ModelContext) {
        for r in ex.records ?? [] { context.delete(r) }
        let sessions = (ex.workoutExercises ?? [])
            .filter { $0.workout?.endedAt != nil }
            .sorted { ($0.workout?.startedAt ?? .distantPast) < ($1.workout?.startedAt ?? .distantPast) }
        var best: [PRKind: Double] = [:]
        for we in sessions {
            let sets = we.completedSets.filter { $0.kind.counts && $0.hasAmount }
            let kinds: [PRKind] = ex.tracking == .distance ? [.weight, .distance] : [.e1RM, .weight]
            for kind in kinds {
                let value: (SetEntry) -> Double = { $0.value(for: kind) }
                guard let top = sets.max(by: { value($0) < value($1) }) else { continue }
                if value(top) > 0, value(top) > (best[kind] ?? 0) + 0.001 {
                    best[kind] = value(top)
                    context.insert(PersonalRecord(exercise: ex, set: top, kind: kind, value: value(top)))
                }
            }
        }
    }
}

// MARK: - Export

@MainActor
enum Exporter {
    /// Every finished workout, one row per set, in Strong's CSV layout.
    static func csv(_ context: ModelContext) -> String {
        let workouts = (try? context.fetch(FetchDescriptor<Workout>(
            predicate: #Predicate { $0.endedAt != nil }, sortBy: [SortDescriptor(\.startedAt)]))) ?? []
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var out = "Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE\n"
        for w in workouts {
            let mins = Int(w.duration / 60)
            let dur = mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
            for we in w.ordered {
                var n = 0
                for s in we.completedSets {
                    let order: String
                    switch s.kind {
                    case .warmup: order = "W"
                    case .drop: order = "D"
                    case .failure: order = "F"
                    case .working:
                        // Left and right rows of a pair share a set number.
                        if s.side != .right { n += 1 }
                        order = "\(n)"
                    }
                    let cells = [f.string(from: w.startedAt), w.name, dur, we.name, order, Units.format(s.weight),
                                 "\(s.reps)", distanceCell(s), "0", we.notes, w.notes, s.rpe.map { RPE.format($0) } ?? ""]
                    out += cells.map(quote).joined(separator: ",") + "\n"
                }
            }
        }
        return out
    }

    /// Strong writes distance in km or miles; carries go out the same way so Strong reads them.
    private static func distanceCell(_ s: SetEntry) -> String {
        guard s.isDistance, s.distance > 0 else { return "0" }
        let km = Units.current == .kg
        let v = km ? s.distance / 1000 : s.distance * 0.9144 / 1609.344
        return String(format: "%.4f", v)
    }

    static func file(_ context: ModelContext) throws -> URL {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("LiftLog export \(f.string(from: Date())) (\(Units.symbol)).csv")
        try csv(context).write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private static func quote(_ s: String) -> String {
        s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" })
            ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}
