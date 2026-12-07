import HealthKit
import SwiftUI
import WatchKit

@main
struct LiftLogWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            WatchRoot()
                .environment(WatchDelegate.model)
                .tint(.liftGreen)
        }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate {
    static let model = WatchModel()

    /// The phone opened us with a workout configuration: start heart rate right away.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        WatchDelegate.model.startHealthWorkout(workoutConfiguration)
    }
}


struct WatchRoot: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        NavigationStack {
            Group {
                if let summary = model.local?.summary {
                    SummaryScreen(summary: summary)
                        .transition(.opacity)
                } else if model.localActive {
                    // The watch's own workout: the set screen, and a page to finish it (#26).
                    TabView {
                        WorkoutRemote()
                        EndWorkoutPage()
                    }
                    .tabViewStyle(.verticalPage)
                    .transition(.opacity)
                } else if model.state.active {
                    WorkoutRemote()
                        .transition(.opacity)
                } else if let next = model.state.upNext {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            if let line = model.state.programLine {
                                Text(line).font(.footnote).foregroundStyle(.secondary)
                            }
                            if model.state.restNext == true {
                                Label("Rest suggested today", systemImage: "bed.double.fill")
                                    .font(.footnote).foregroundStyle(Color(red: 0.62, green: 0.76, blue: 1))
                            }
                            Text(model.state.restNext == true ? "Next workout" : "Next up")
                                .font(.footnote).foregroundStyle(.secondary)
                            Text(next).font(.title3.bold()).lineLimit(2)
                            Button {
                                model.actionButtonPress()
                            } label: {
                                Label("Start", systemImage: "play.fill")
                                    .font(.headline)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .tint(.liftGreen)
                            .foregroundStyle(.black)
                            .buttonStyle(.borderedProminent)
                            if model.local?.routines.isEmpty == false {
                                NavigationLink {
                                    RoutinePicker()
                                } label: {
                                    Text("Other routine").frame(maxWidth: .infinity)
                                }
                            }
                            Text("Or press the Action button")
                                .font(.caption2).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .transition(.opacity)
                } else {
                    ScrollView {
                    VStack(spacing: 8) {
                        Image(systemName: "dumbbell.fill")
                            .font(.title)
                            .foregroundStyle(Color.liftGreen)
                        Text("No routines on your watch yet")
                            .multilineTextAlignment(.center)
                            .font(.headline)
                        Text("Routines sync from LiftLog on your iPhone or Mac through iCloud. Or start an empty workout and add exercises here.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        if model.local != nil {
                            Button("Empty workout") { model.startLocalEmpty() }
                                .font(.footnote)
                        }
                    }
                    }
                    .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.22), value: model.state.active)
            .animation(.snappy(duration: 0.22), value: model.local?.summary)
            #if DEBUG
            .task { WatchDemo.loadIfRequested(model) }
            #endif
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    if let hr = model.heartRate {
                        Label("\(Int(hr))", systemImage: "heart.fill")
                            .labelStyle(.titleAndIcon)
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.red)
                    }
                }
            }
        }
    }
}

/// One screen: the next set with a big Tick, or the rest countdown.
struct WorkoutRemote: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let st = model.state
        Group {
            if st.isResting, let start = st.restStartedAt, let end = st.restEndsAt {
                RestRemote(start: start, end: end, state: st)
                    .transition(.blurReplace)
            } else if st.hasSet {
                SetRemote(state: st)
                    .transition(.blurReplace)
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.largeTitle)
                        .foregroundStyle(Color.liftGreen)
                    Text(st.totalSets == 0 ? "No exercises yet" : "All sets done")
                        .font(.headline)
                    if model.localActive {
                        if st.totalSets > 0 {
                            Button("Add a set") { model.addSetLocal() }
                                .font(.footnote)
                        }
                        NavigationLink("Add exercise") { ExercisePicker() }
                            .font(.footnote)
                        if st.totalSets > 0 { FinishButton() }
                    } else {
                        Text("Finish on your phone")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: st.isResting)
        .animation(.snappy(duration: 0.2), value: st.setTitle + st.exercise)
    }
}

struct SetRemote: View {
    @Environment(WatchModel.self) private var model
    let state: WatchState
    /// The crown turns the weight of the watch's own workout (#26).
    @State private var crown: Double = 0

    var body: some View {
        VStack(spacing: 4) {
            VStack(spacing: 0) {
                Text(state.exercise)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("exercise")
                Text([state.setTitle, state.lastTime].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("setLine")
            }
            HStack(spacing: 4) {
                stepper(value: "\(state.weightText)", unit: state.unit,
                        minus: .adjustWeight(-1), plus: .adjustWeight(1), id: "weight")
                Text("×").foregroundStyle(.secondary)
                stepper(value: "\(state.reps)", unit: state.repsUnit ?? "reps",
                        minus: .adjustReps(-1), plus: .adjustReps(1), id: "reps")
            }
            if model.localActive {
                HStack(spacing: 6) {
                    Button(state.rpe.map { "RPE \(RPE.format($0))" } ?? "RPE") { model.cycleRPELocal() }
                        .accessibilityIdentifier("rpe")
                    Button("+ set") { model.addSetLocal() }
                        .accessibilityIdentifier("addSet")
                }
                .font(.caption2.weight(.semibold))
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
            Button {
                model.send(.tick)
            } label: {
                Label("Tick set", systemImage: "checkmark")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(.liftGreen)
            .foregroundStyle(.black)
            .accessibilityIdentifier("tick")
            Text("\(state.doneSets)/\(state.totalSets) sets")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("setsDone")
        }
        .focusable(model.localActive)
        .digitalCrownRotation($crown, from: 0, through: 2000, by: state.weightStep ?? 5,
                              sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: state.setUID, initial: true) { crown = state.weight }
        .onChange(of: state.weight) { _, w in if abs(w - crown) > 0.001 { crown = w } }
        .onChange(of: crown) { _, value in
            guard model.localActive, abs(value - state.weight) > 0.001 else { return }
            model.setWeightLocal(value)
        }
    }

    private func stepper(value: String, unit: String, minus: WatchCommand, plus: WatchCommand, id: String) -> some View {
        VStack(spacing: 0) {
            Button { model.send(plus) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("\(id)Up")
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
                .accessibilityIdentifier(id)
            Text(unit)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Button { model.send(minus) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("\(id)Down")
        }
        .frame(maxWidth: .infinity)
    }
}

struct RestRemote: View {
    @Environment(WatchModel.self) private var model
    let start: Date
    let end: Date
    let state: WatchState
    private var tint: Color { state.restLabel == nil ? .liftGreen : .orange }

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    let total = max(end.timeIntervalSince(start), 1)
                    let left = max(end.timeIntervalSince(ctx.date), 0)
                    ZStack {
                        Circle().stroke(tint.opacity(0.2), lineWidth: 8)
                        Circle()
                            .trim(from: 0, to: left / total)
                            .stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .animation(.linear(duration: 0.5), value: left)
                    }
                }
                VStack(spacing: 0) {
                    Text(state.restLabel == nil ? "REST" : "SWITCH")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(tint)
                        .accessibilityIdentifier("restLabel")
                    Text(timerInterval: start...end, countsDown: true)
                        .font(.title.weight(.bold).monospacedDigit())
                        .multilineTextAlignment(.center)
                }
            }
            .frame(width: 112, height: 112)
            if state.hasSet {
                Text("Next: \(state.weightText) × \(state.reps)\(state.repsUnit.map { " \($0)" } ?? "") · \(state.exercise)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            HStack(spacing: 6) {
                Button("−15") { model.send(.adjustRest(-15)) }
                Button("Skip") { model.send(.skipRest) }
                    .tint(.liftGreen)
                Button("+15") { model.send(.adjustRest(15)) }
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.bordered)
        }
    }
}

/// Pick any routine, or an empty workout, to start on the watch (#26).
struct RoutinePicker: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let routines = model.local?.routines {
                ForEach(routines) { r in
                    Button(r.name) {
                        model.startLocal(r)
                        dismiss()
                    }
                }
            }
            Button {
                model.startLocalEmpty()
                dismiss()
            } label: {
                Text("Empty workout").foregroundStyle(Color.liftGreen)
            }
        }
        .navigationTitle("Start")
    }
}

/// Swipe up from the set screen: finish or discard the watch's own workout. Both need a second
/// tap, inline, never a popup.
struct EndWorkoutPage: View {
    @Environment(WatchModel.self) private var model
    @State private var confirmDiscard = false

    var body: some View {
        VStack(spacing: 8) {
            Text(model.state.workoutName).font(.headline).lineLimit(1)
            if let start = model.state.startedAt {
                Text(start, style: .timer).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            FinishButton()
            NavigationLink("Add exercise") { ExercisePicker() }
                .font(.footnote)
            Button(confirmDiscard ? "Tap again to discard" : "Discard") {
                if confirmDiscard { model.discardLocal() } else { confirmDiscard = true }
            }
            .font(.footnote)
            .foregroundStyle(confirmDiscard ? .red : .secondary)
        }
        .task(id: confirmDiscard) {
            guard confirmDiscard else { return }
            try? await Task.sleep(for: .seconds(3))
            confirmDiscard = false
        }
    }
}

struct FinishButton: View {
    @Environment(WatchModel.self) private var model
    @State private var confirm = false

    var body: some View {
        Button {
            if confirm { model.finishLocal() } else { confirm = true }
        } label: {
            Text(confirm ? "Tap again to finish" : "Finish")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .tint(.liftGreen)
        .foregroundStyle(.black)
        .task(id: confirm) {
            guard confirm else { return }
            try? await Task.sleep(for: .seconds(3))
            confirm = false
        }
    }
}

/// After finishing on the watch.
struct SummaryScreen: View {
    @Environment(WatchModel.self) private var model
    let summary: WatchSummary

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(summary.name) done").font(.headline).accessibilityIdentifier("summaryTitle")
                Text(([Duration.seconds(summary.duration).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated)),
                       "\(summary.sets) sets"] + (summary.calories.map { ["\(Int($0)) kcal"] } ?? []))
                    .joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("summaryLine")
                ForEach(summary.prs, id: \.self) { pr in
                    Label(pr, systemImage: "trophy.fill").font(.caption).foregroundStyle(.yellow)
                }
                if let hr = summary.avgHeartRate {
                    Label("Avg \(Int(hr))", systemImage: "heart.fill").font(.caption).foregroundStyle(.red)
                }
                Text("Saved on your watch. It syncs through iCloud.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(.top, 4)
                Button("Done") { model.local?.summary = nil }
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

/// Add an exercise to the watch's own workout, from the library (#26).
struct ExercisePicker: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let all = model.local?.exercises ?? []
        let shown = query.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(query) }
        List(shown) { e in
            Button(e.name) {
                model.addExerciseLocal(e)
                dismiss()
            }
        }
        .searchable(text: $query)
        .navigationTitle("Add")
    }
}
