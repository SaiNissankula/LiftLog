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

extension Color {
    static let liftGreen = Color(red: 0.322, green: 0.780, blue: 0.204)
}

struct WatchRoot: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        NavigationStack {
            Group {
                if model.state.active {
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
                            Text("Or press the Action button")
                                .font(.caption2).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    .transition(.opacity)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "dumbbell.fill")
                            .font(.title)
                            .foregroundStyle(Color.liftGreen)
                        Text("Start a workout on your phone")
                            .multilineTextAlignment(.center)
                            .font(.headline)
                        Text("Sets, rest and heart rate show up here.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.22), value: model.state.active)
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
                    Text("All sets done")
                        .font(.headline)
                    Text("Finish on your phone")
                        .font(.caption)
                        .foregroundStyle(.secondary)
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

    var body: some View {
        VStack(spacing: 4) {
            VStack(spacing: 0) {
                Text(state.exercise)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(state.setTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 4) {
                stepper(value: "\(state.weightText)", unit: state.unit,
                        minus: .adjustWeight(-1), plus: .adjustWeight(1))
                Text("×").foregroundStyle(.secondary)
                stepper(value: "\(state.reps)", unit: state.repsUnit ?? "reps",
                        minus: .adjustReps(-1), plus: .adjustReps(1))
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
            Text("\(state.doneSets)/\(state.totalSets) sets")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    private func stepper(value: String, unit: String, minus: WatchCommand, plus: WatchCommand) -> some View {
        VStack(spacing: 0) {
            Button { model.send(plus) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .contentTransition(.numericText())
                .animation(.snappy, value: value)
            Text(unit)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
            Button { model.send(minus) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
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
