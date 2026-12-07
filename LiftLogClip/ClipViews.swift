import StoreKit
import SwiftData
import SwiftUI

/// Workout running: the full app's workout screen. Otherwise the clip's own short flow.
/// Held wide (Duo open), every screen is two panes split at the fold, like the app.
struct ClipRootView: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(ClipModel.self) private var clip

    var body: some View {
        Group {
            if session.isActive {
                WorkoutView()
                    .transition(.opacity.combined(with: .offset(y: 30)))
            } else {
                switch clip.phase {
                case .waiting: ClipMessage(icon: "link", title: "Open a shared routine",
                                           text: "Tap a LiftLog routine link to log it here, no install needed.")
                case .broken(let why): ClipMessage(icon: "exclamationmark.triangle", title: "This link didn't open",
                                                    text: why + " Ask for a fresh link.")
                case .pick(let shared): RoutinePicker(shared: shared)
                case .ready(let shared, let r): StartCard(shared: shared, routine: r)
                case .done(let summary): ClipDoneView(summary: summary)
                }
            }
        }
        .animation(.snappy(duration: 0.25), value: session.isActive)
    }
}

/// Left/right at the fold when held wide, stacked otherwise.
private struct TwoPane<Left: View, Right: View>: View {
    @Environment(\.horizontalSizeClass) private var hSize
    private let left: Left
    private let right: Right

    init(@ViewBuilder left: () -> Left, @ViewBuilder right: () -> Right) {
        self.left = left()
        self.right = right()
    }

    var body: some View {
        GeometryReader { geo in
            if geo.size.width > geo.size.height * 1.05 && hSize == .regular {
                HStack(spacing: 0) {
                    ScrollView { left.padding(24) }
                        .frame(width: geo.size.width / 2)
                    ScrollView { right.padding(24) }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color(.secondarySystemBackground))
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) { left; right }
                        .padding(20)
                }
            }
        }
    }
}

private struct ClipMessage: View {
    let icon: String
    let title: String
    let text: String

    var body: some View {
        ContentUnavailableView(title, systemImage: icon, description: Text(text))
    }
}

// MARK: - Picking a routine

/// A program link: pick which of its routines to do today.
struct RoutinePicker: View {
    @Environment(ClipModel.self) private var clip
    let shared: SharedProgram

    var body: some View {
        let workouts = Array(Set(shared.slots.compactMap(\.routine))).sorted()
        TwoPane {
            VStack(alignment: .leading, spacing: 8) {
                Text("SHARED PROGRAM").font(.caption.weight(.heavy)).foregroundStyle(Color.liftGreen)
                Text(shared.displayName).font(.largeTitle.bold())
                Text(shared.summaryLine).foregroundStyle(.secondary)
                Text("Pick today's workout. You can log one routine here; the full app runs the whole program.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } right: {
            VStack(spacing: 10) {
                ForEach(workouts, id: \.self) { i in
                    let r = shared.routines[i]
                    Button { clip.choose(i, in: shared) } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name.isEmpty ? "Workout" : r.name).font(.headline)
                                Text(names(r)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 14))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func names(_ r: SharedProgram.RoutineSpec) -> String {
        r.items.compactMap { shared.exercises.indices.contains($0.exercise) ? shared.exercises[$0.exercise].name : nil }
            .joined(separator: ", ")
    }
}

// MARK: - Start card

/// The routine as shared: its exercises and targets, and one Start button.
struct StartCard: View {
    @Environment(ClipModel.self) private var clip
    @Environment(WorkoutSession.self) private var session
    @Environment(\.modelContext) private var context
    @AppStorage("unit") private var unit: WeightUnit = .lb
    let shared: SharedProgram
    let routine: Int

    var body: some View {
        let r = shared.routines[routine]
        let isProgram = shared.slots.compactMap(\.routine).count > 1 || shared.slots.contains(where: \.isRest)
        TwoPane {
            VStack(alignment: .leading, spacing: 12) {
                if isProgram {
                    Button { clip.backToPicker(shared) } label: {
                        Label(shared.displayName, systemImage: "chevron.left").font(.subheadline)
                    }
                }
                Text("SHARED ROUTINE").font(.caption.weight(.heavy)).foregroundStyle(Color.liftGreen)
                Text(r.name.isEmpty ? "Workout" : r.name).font(.largeTitle.bold())
                Text("\(r.items.count) exercises · \(r.items.reduce(0) { $0 + max($1.sets, 1) }) sets")
                    .foregroundStyle(.secondary)
                Button {
                    Feedback.tap()
                    clip.start(shared, routine: routine, session: session)
                } label: {
                    Text("Start workout").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(GymButtonStyle(prominent: true))
                .padding(.top, 8)
                Text("Logs right here, no install. Get LiftLog after and this workout comes with you.")
                    .font(.footnote).foregroundStyle(.secondary)
                // No settings screen in the clip: pick lb or kg before starting.
                Picker("Weights in", selection: Binding(get: { unit }, set: { new in
                    guard new != unit else { return }
                    Feedback.tap()
                    UnitSync.choose(new, in: context)
                })) {
                    ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 160)
                .accessibilityLabel("Weight unit")
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } right: {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(r.items.enumerated()), id: \.offset) { _, item in
                    if shared.exercises.indices.contains(item.exercise) {
                        let ex = shared.exercises[item.exercise]
                        HStack(alignment: .firstTextBaseline) {
                            Text(ex.name).font(.headline)
                            Spacer(minLength: 8)
                            Text(target(item, ex)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                        Divider()
                    }
                }
            }
        }
    }

    private func target(_ item: SharedProgram.ItemSpec, _ ex: SharedProgram.ExerciseSpec) -> String {
        let reps = ex.tracking == .distance ? "" : " × " + (item.repLow == item.repHigh ? "\(item.repLow)" : "\(item.repLow)–\(item.repHigh)")
        let rpe = item.rpe.map { " @ \(RPE.format($0))" } ?? ""
        return "\(max(item.sets, 1))\(reps)\(rpe)"
    }
}

// MARK: - Done

/// After Save: the workout in numbers, then the App Store overlay for the full app.
struct ClipDoneView: View {
    @Environment(ClipModel.self) private var clip
    let summary: ClipSummary
    @State private var showOverlay = false

    var body: some View {
        TwoPane {
            VStack(alignment: .leading, spacing: 18) {
                Label("Workout saved", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(Color.liftGreen)
                Text(summary.name).font(.largeTitle.bold())
                HStack(spacing: 24) {
                    stat("Time", summary.duration.clock)
                    stat("Sets", "\(summary.sets)")
                    stat("Volume", "\(Units.format(summary.volume.rounded())) \(Units.symbol)")
                }
                Text("Get LiftLog to keep it: the app picks up this workout and the routine on first launch.")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button("Get LiftLog") { Feedback.tap(); showOverlay = true }
                        .buttonStyle(GymButtonStyle(prominent: true))
                    Button("Do it again") { clip.again() }
                        .buttonStyle(GymButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } right: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Best sets").font(.headline)
                ForEach(summary.rows) { row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(row.sets) sets · \(row.best)").monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .padding(.vertical, 4)
                    Divider()
                }
            }
        }
        .appStoreOverlay(isPresented: $showOverlay) {
            SKOverlay.AppClipConfiguration(position: .bottom)
        }
        .task {
            // Let the summary land first, then offer the app.
            try? await Task.sleep(for: .seconds(1))
            showOverlay = true
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold().monospacedDigit())
        }
    }
}
