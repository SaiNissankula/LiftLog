import SwiftData
import SwiftUI

private let ground = Color(red: 0.043, green: 0.051, blue: 0.047)
private let card = Color(red: 0.09, green: 0.10, blue: 0.098)
private let muted = Color(red: 0.61, green: 0.64, blue: 0.62)
private let track = Color(red: 0.15, green: 0.17, blue: 0.16)

struct DashboardView: View {
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt)
    private var workouts: [Workout]
    @Query private var records: [PersonalRecord]
    @Query(filter: #Predicate<Program> { $0.isActive }, sort: \Program.createdAt, order: .reverse)
    private var programs: [Program]

    var body: some View {
        let stats = VanityStats(workouts: workouts, records: records)
        Group {
            if stats.workoutCount == 0 { waiting } else { dashboard(stats) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ground)
        .foregroundStyle(.white)
    }

    private var waiting: some View {
        VStack(spacing: 24) {
            Text("LiftLog").font(.system(size: 76, weight: .heavy))
            Text("Waiting for your workouts from iCloud.")
                .font(.system(size: 36, weight: .semibold))
            Text("Sign in to iCloud on this Apple TV with the same Apple Account as your iPhone.")
                .font(.system(size: 28)).foregroundStyle(muted)
        }
    }

    private func dashboard(_ s: VanityStats) -> some View {
        VStack(alignment: .leading, spacing: 40) {
            HStack(alignment: .firstTextBaseline) {
                Text("LiftLog").font(.system(size: 56, weight: .heavy))
                Text("All time").font(.system(size: 28)).foregroundStyle(muted).padding(.leading, 16)
                Spacer()
                if let last = s.lastWorkout {
                    Text("Last workout: \(last.name) · \(Self.ago(last.date))")
                        .font(.system(size: 26)).foregroundStyle(muted)
                }
            }

            HStack(spacing: 32) {
                tile("Strongest lift") {
                    big(s.strongest.map { Units.format($0.e1RM.rounded()) } ?? "–", unit: Units.symbol, accent: true)
                    caption(s.strongest.map { "\($0.exercise) · est. 1RM" } ?? "No lifts yet")
                }
                tile("Longest streak") {
                    big("\(s.streak.longest)", unit: s.streak.longest == 1 ? "week" : "weeks")
                    caption(s.streak.current > 0 ? "Now on week \(s.streak.current)" : "Start a new one this week")
                }
                tile("Most-hit exercise") {
                    name(s.mostHit?.exercise ?? "–")
                    caption(s.mostHit.map { "\($0.sets) sets · \($0.workouts) workouts" } ?? "")
                }
                tile("Last PR") {
                    name(s.lastPR.map { "\(Units.format($0.weight)) × \($0.reps)" } ?? "None yet")
                    caption(s.lastPR.map { "\($0.exercise) · \(Self.ago($0.date))" } ?? "")
                }
            }

            HStack(alignment: .top, spacing: 32) {
                gainsCard(s.gains)
                VStack(spacing: 32) {
                    tile("Lifetime") {
                        big(Self.compact(s.lifetimeVolume), unit: "\(Units.symbol) moved")
                        caption("\(s.workoutCount) workouts · \(s.setCount.formatted()) sets")
                    }
                    tile("Program") {
                        if let p = programs.first {
                            name("\(p.name) · cycle \(p.cyclesCompleted + 1)")
                            caption(p.nextWorkout.map { "Next up: \($0.title)" } ?? "Cycle done")
                        } else {
                            name("No program")
                            caption("Set one up on your iPhone")
                        }
                    }
                }
                .frame(width: 560)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.horizontal, 96)
        .padding(.vertical, 72)
    }

    private func gainsCard(_ gains: [VanityStats.Gain]) -> some View {
        let top = gains.first?.percent ?? 1
        return VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .firstTextBaseline) {
                Text("Getting stronger").font(.system(size: 36, weight: .bold))
                Spacer()
                Text("est. 1RM, last \(VanityStats.gainWindowDays) days").font(.system(size: 24)).foregroundStyle(muted)
            }
            if gains.isEmpty {
                caption("Log an exercise twice in \(VanityStats.gainWindowDays) days to see it here.")
            }
            ForEach(Array(gains.enumerated()), id: \.offset) { i, g in
                HStack(spacing: 24) {
                    Text("\(i + 1)").foregroundStyle(muted).frame(width: 40, alignment: .leading)
                    Text(g.exercise).fontWeight(.semibold).lineLimit(1).frame(width: 380, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(track)
                            Capsule().fill(Color.liftGreen).frame(width: max(18, geo.size.width * g.percent / top))
                        }
                    }
                    .frame(height: 18)
                    Text("+\(g.percent.formatted(.number.precision(.fractionLength(1))))%")
                        .fontWeight(.heavy).foregroundStyle(Color.liftGreen).frame(width: 150, alignment: .trailing)
                }
                .font(.system(size: 30))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 40).padding(.vertical, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(card, in: .rect(cornerRadius: 28))
    }

    private func tile<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased()).font(.system(size: 24, weight: .semibold)).kerning(1).foregroundStyle(muted)
            content()
        }
        .padding(36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(card, in: .rect(cornerRadius: 28))
    }

    private func big(_ value: String, unit: String, accent: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(value).font(.system(size: 88, weight: .heavy)).foregroundStyle(accent ? Color.liftGreen : .white)
            Text(unit).font(.system(size: 36, weight: .semibold)).foregroundStyle(muted)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
    }

    private func name(_ text: String) -> some View {
        Text(text).font(.system(size: 54, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.6)
    }

    private func caption(_ text: String) -> some View {
        Text(text).font(.system(size: 28)).lineLimit(1).minimumScaleFactor(0.7)
    }

    static func ago(_ date: Date, now: Date = Date()) -> String {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: date),
                                                   to: Calendar.current.startOfDay(for: now)).day ?? 0
        switch days {
        case ..<1: return "today"
        case 1: return "yesterday"
        default: return "\(days) days ago"
        }
    }

    /// 1,840,000 → "1.84M", 52,300 → "52.3K".
    static func compact(_ v: Double) -> String {
        switch v {
        case 1_000_000...: return (v / 1_000_000).formatted(.number.precision(.significantDigits(3))) + "M"
        case 10_000...: return (v / 1_000).formatted(.number.precision(.significantDigits(3))) + "K"
        default: return Units.format(v.rounded())
        }
    }
}
