import LiftLogKit
import SwiftUI

/// A finished workout from the iPhone, read-only. The Mac plans; the phone logs.
struct WorkoutDetail: View {
    let workout: Workout

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(workout.name).font(.largeTitle.weight(.semibold))
                    Text(workout.startedAt, format: .dateTime.weekday(.wide).month().day().year().hour().minute())
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 28) {
                    stat("Duration", workout.duration.clock)
                    stat("Volume", "\(Units.format(workout.volume.rounded())) \(Units.symbol)")
                    stat("Sets", "\(workout.ordered.reduce(0) { $0 + $1.completedSetCount })")
                    stat("PRs", "\(workout.prs.count)")
                }
                ForEach(workout.ordered) { we in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(we.name).font(.headline)
                            if we.supersetGroup != nil {
                                Text("SS").font(.caption2.weight(.heavy)).foregroundStyle(.orange)
                            }
                        }
                        ForEach(we.completedSets) { set in
                            HStack(spacing: 10) {
                                Text(setNumber(set, in: we))
                                    .frame(width: 32, alignment: .leading)
                                    .foregroundStyle(.secondary)
                                Text(set.fullLabel).monospacedDigit()
                                if let rpe = set.rpe {
                                    Text("@ \(RPE.format(rpe))").foregroundStyle(.secondary)
                                }
                                if !(set.records ?? []).isEmpty {
                                    Text("PR").font(.caption2.weight(.heavy)).foregroundStyle(Color.liftGreen)
                                }
                            }
                            .font(.callout)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                }
                if !workout.notes.isEmpty {
                    Text(workout.notes).foregroundStyle(.secondary)
                }
            }
            .padding(24)
            .frame(maxWidth: 720, alignment: .leading)
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
        }
    }

    private func setNumber(_ set: SetEntry, in we: WorkoutExercise) -> String {
        if set.kind == .warmup { return "W" }
        let n = we.workingNumber(of: set).map(String.init) ?? ""
        return n + set.kind.short + (set.side?.rawValue ?? "")
    }
}
