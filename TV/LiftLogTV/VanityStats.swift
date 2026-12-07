import Foundation
import SwiftData

/// The numbers the TV shows. All read-only, worked out from finished workouts.
/// Weights are converted to the current unit, since each workout keeps the unit it was logged in (#65).
struct VanityStats: Equatable {
    struct Lift: Equatable { var exercise: String; var e1RM: Double }
    struct MostHit: Equatable { var exercise: String; var sets: Int; var workouts: Int }
    struct PR: Equatable { var exercise: String; var weight: Double; var reps: Int; var date: Date }
    struct Gain: Equatable { var exercise: String; var percent: Double }
    struct Streak: Equatable { var longest: Int; var current: Int }

    var strongest: Lift?
    /// Weeks in a row with at least one workout. Shown on the TV only, never on the phone.
    var streak = Streak(longest: 0, current: 0)
    var mostHit: MostHit?
    var lastPR: PR?
    /// Biggest est. 1RM gains in the window, best first, at most five.
    var gains: [Gain] = []
    var lifetimeVolume: Double = 0
    var workoutCount = 0
    var setCount = 0
    var lastWorkout: (name: String, date: Date)?

    static func == (a: VanityStats, b: VanityStats) -> Bool {
        a.strongest == b.strongest && a.streak == b.streak && a.mostHit == b.mostHit && a.lastPR == b.lastPR
            && a.gains == b.gains && a.lifetimeVolume == b.lifetimeVolume && a.workoutCount == b.workoutCount
            && a.setCount == b.setCount && a.lastWorkout?.name == b.lastWorkout?.name
            && a.lastWorkout?.date == b.lastWorkout?.date
    }

    static let gainWindowDays = 90

    init() {}

    init(workouts all: [Workout], records: [PersonalRecord], unit: WeightUnit = Units.current,
         now: Date = Date(), calendar: Calendar = .current) {
        let workouts = all.filter { $0.endedAt != nil }.sorted { $0.startedAt < $1.startedAt }
        workoutCount = workouts.count
        if let last = workouts.last { lastWorkout = (last.name, last.endedAt!) }

        var bestByExercise: [String: Double] = [:]
        var setsByExercise: [String: Int] = [:]
        var workoutsByExercise: [String: Int] = [:]
        // Per exercise, each session's best e1RM inside the gain window, oldest first.
        var sessions: [String: [Double]] = [:]
        let windowStart = calendar.date(byAdding: .day, value: -Self.gainWindowDays, to: now)!

        for w in workouts {
            let k = Self.factor(from: w.unitRaw, to: unit)
            lifetimeVolume += w.volume * k
            for we in w.ordered {
                let counted = we.completedSets.filter { $0.kind.counts && $0.isSetMarker }
                guard !counted.isEmpty else { continue }
                let name = we.name
                setCount += counted.count
                setsByExercise[name, default: 0] += counted.count
                workoutsByExercise[name, default: 0] += 1
                guard we.tracking == .reps else { continue }
                let best = (counted.map(\.e1RM).max() ?? 0) * k
                guard best > 0 else { continue }
                bestByExercise[name] = max(bestByExercise[name] ?? 0, best)
                if w.startedAt >= windowStart { sessions[name, default: []].append(best) }
            }
        }

        strongest = bestByExercise.max { ($0.value, $1.key) < ($1.value, $0.key) }
            .map { Lift(exercise: $0.key, e1RM: $0.value) }
        mostHit = setsByExercise.max { ($0.value, $1.key) < ($1.value, $0.key) }
            .map { MostHit(exercise: $0.key, sets: $0.value, workouts: workoutsByExercise[$0.key] ?? 0) }
        gains = sessions.compactMap { name, bests -> Gain? in
            guard bests.count >= 2, let first = bests.first, first > 0,
                  let top = bests.dropFirst().max(), top > first else { return nil }
            return Gain(exercise: name, percent: (top - first) / first * 100)
        }
        .sorted { ($0.percent, $1.exercise) > ($1.percent, $0.exercise) }
        .prefix(5).map { $0 }

        if let r = records.max(by: { $0.achievedAt < $1.achievedAt }) {
            let k = Self.factor(from: r.unitRaw, to: unit)
            lastPR = PR(exercise: r.exercise?.name ?? r.setEntry?.workoutExercise?.name ?? "Lift",
                        weight: r.weight * k, reps: r.reps, date: r.achievedAt)
        }
        streak = Self.weekStreak(workouts.map(\.startedAt), now: now, calendar: calendar)
    }

    /// Longest run of calendar weeks with a workout, and the run still going. A run is still going
    /// if it reaches this week or last week, so Monday morning doesn't reset it.
    static func weekStreak(_ dates: [Date], now: Date, calendar: Calendar) -> Streak {
        func week(_ d: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: d)!.start }
        let weeks = Set(dates.map(week)).sorted()
        guard !weeks.isEmpty else { return Streak(longest: 0, current: 0) }
        var longest = 1, run = 1
        for (a, b) in zip(weeks, weeks.dropFirst()) {
            run = calendar.date(byAdding: .weekOfYear, value: 1, to: a) == b ? run + 1 : 1
            longest = max(longest, run)
        }
        let thisWeek = week(now)
        let lastWeek = calendar.date(byAdding: .weekOfYear, value: -1, to: thisWeek)!
        let current = weeks.last == thisWeek || weeks.last == lastWeek ? run : 0
        return Streak(longest: longest, current: current)
    }

    static func factor(from raw: String?, to unit: WeightUnit) -> Double {
        let from = WeightUnit(rawValue: raw ?? "lb") ?? .lb
        if from == unit { return 1 }
        return unit == .lb ? 2.20462 : 1 / 2.20462
    }
}
