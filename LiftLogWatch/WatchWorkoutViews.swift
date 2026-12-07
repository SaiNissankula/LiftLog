import SwiftUI

/// Home with nothing running (0.4): every routine as a card, the program's next one first.
struct RoutineHome: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let local = model.local
        let next = local?.upNext
        let others = (local?.routines ?? []).filter { $0 !== next }
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if let line = model.state.programLine {
                    Text(line).font(.footnote).foregroundStyle(.secondary)
                }
                if let next {
                    Button { model.startLocal() } label: {
                        RoutineCard(routine: next, label: model.state.restNext == true ? "NEXT WORKOUT" : "NEXT UP",
                                    highlighted: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("routine-\(next.name)")
                }
                ForEach(others) { r in
                    Button { model.startLocal(r) } label: { RoutineCard(routine: r, label: nil, highlighted: false) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("routine-\(r.name)")
                }
                Button("Empty workout") { model.startLocalEmpty() }
                    .font(.footnote)
                    .foregroundStyle(Color.liftGreen)
                    .padding(.top, 4)
            }
        }
        .navigationTitle("Routines")
    }
}

private struct RoutineCard: View {
    let routine: Routine
    let label: String?
    let highlighted: Bool

    var body: some View {
        let items = routine.orderedItems
        VStack(alignment: .leading, spacing: 1) {
            if let label {
                Text(label).font(.system(size: 10, weight: .bold)).foregroundStyle(Color.liftGreen)
            }
            Text(routine.name).font(.headline).lineLimit(2)
            Text("\(items.count) exercises · \(items.reduce(0) { $0 + $1.targetSets }) sets")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.1), in: .rect(cornerRadius: 12))
        .overlay {
            if highlighted { RoundedRectangle(cornerRadius: 12).stroke(Color.liftGreen, lineWidth: 1.5) }
        }
        .contentShape(.rect)
    }
}

/// The watch's own workout (0.4): the whole workout as a list, with the set screen pushed on top.
/// Starting opens the set screen; back shows the list; tapping an exercise opens its next open set.
struct LocalWorkout: View {
    @Environment(WatchModel.self) private var model
    @State private var showSet = true

    var body: some View {
        let local = model.local
        let exercises = local?.workout?.ordered ?? []
        List {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        if let hr = model.heartRate {
                            Label("\(Int(hr))", systemImage: "heart.fill").foregroundStyle(.red)
                        }
                        Spacer()
                        if let kcal = model.calories {
                            Label("\(Int(kcal)) kcal", systemImage: "flame.fill").foregroundStyle(.orange)
                        }
                    }
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .labelStyle(.titleAndIcon)
                    HStack(alignment: .firstTextBaseline) {
                        Text(model.state.workoutName).font(.headline).lineLimit(1)
                        Spacer()
                        if let start = model.state.startedAt {
                            Text(start, style: .timer).font(.footnote.monospacedDigit())
                        }
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(exercises) { we in
                    Button {
                        model.openLocal(we)
                        showSet = true
                    } label: {
                        ExerciseRowView(we: we, isCurrent: we === local?.selected?.workoutExercise)
                    }
                    .accessibilityIdentifier("exercise-\(we.name)")
                }
            }
            Section {
                NavigationLink("Add exercise") { ExercisePicker() }
                FinishButton()
                    .listRowBackground(Color.clear)
                DiscardButton()
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle(model.state.workoutName)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showSet) { LocalSetScreen() }
    }
}

private struct ExerciseRowView: View {
    let we: WorkoutExercise
    let isCurrent: Bool

    var body: some View {
        let sets = we.orderedSets.filter { $0.kind != .warmup && $0.isSetMarker }
        let done = sets.filter(\.isCompleted).count
        VStack(alignment: .leading, spacing: 1) {
            Text(we.name).font(.headline).lineLimit(2)
            Text("\(done)/\(sets.count) sets")
                .font(.caption2)
                .foregroundStyle(isCurrent || (done == sets.count && done > 0) ? Color.liftGreen : .secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One set at a time. Swipe up for this set's extras.
struct LocalSetScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var page = 0

    var body: some View {
        let st = model.state
        TabView(selection: $page) {
            Group {
                if st.isResting, let start = st.restStartedAt, let end = st.restEndsAt {
                    RestRemote(start: start, end: end, state: st)
                } else if st.hasSet {
                    LocalSetPage(state: st)
                } else {
                    AllDonePage(state: st)
                }
            }
            .animation(.snappy(duration: 0.2), value: st.isResting)
            .tag(0)
            ThisSetPage(state: st, page: $page)
                .tag(1)
        }
        .tabViewStyle(.verticalPage)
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

/// Weight and reps in two big boxes; the crown turns the outlined one. ‹ › walk every set of the
/// workout, done ones too; ✓ logs the set on screen, or reopens it if it's done.
struct LocalSetPage: View {
    @Environment(WatchModel.self) private var model
    let state: WatchState
    private enum Field { case weight, reps }
    @State private var field = Field.weight
    @State private var crown: Double = 0

    var body: some View {
        VStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 0) {
                Text(state.exercise)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("exercise")
                Text(state.setTitle + (state.setDone == true ? " · done" : ""))
                    .font(.caption2)
                    .foregroundStyle(state.setDone == true ? Color.liftGreen : .secondary)
                    .accessibilityIdentifier("setLine")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                box(title: state.unit.uppercased(), value: state.weightText, field: .weight, id: "weight")
                box(title: (state.repsUnit ?? "reps").uppercased(), value: "\(state.reps)", field: .reps, id: "reps")
            }
            Text(previous)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityIdentifier("previous")
            HStack(spacing: 6) {
                Button { model.moveLocal(by: -1) } label: { Image(systemName: "chevron.left") }
                    .frame(width: 40)
                    .disabled(state.canBack != true)
                    .accessibilityIdentifier("back")
                    .accessibilityLabel("Previous set")
                Button { model.send(.tick) } label: {
                    Image(systemName: state.setDone == true ? "arrow.uturn.backward" : "checkmark")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(state.setDone == true ? .gray : .liftGreen)
                .foregroundStyle(state.setDone == true ? .white : .black)
                .accessibilityIdentifier("tick")
                .accessibilityLabel(state.setDone == true ? "Untick set" : "Tick set")
                Button { model.moveLocal(by: 1) } label: { Image(systemName: "chevron.right") }
                    .frame(width: 40)
                    .disabled(state.canForward != true)
                    .accessibilityIdentifier("forward")
                    .accessibilityLabel("Next set")
            }
            .buttonBorderShape(.capsule)
            Text("\(state.doneSets)/\(state.totalSets) sets")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("setsDone")
        }
        .focusable()
        .digitalCrownRotation($crown, from: 0, through: field == .weight ? 2000 : 500,
                              by: field == .weight ? (state.weightStep ?? 5) : (state.repsUnit == nil ? 1 : 5),
                              sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
        .onChange(of: state.setUID, initial: true) { syncCrown() }
        .onChange(of: field) { syncCrown() }
        .onChange(of: state.weight) { if field == .weight { syncCrown() } }
        .onChange(of: state.reps) { if field == .reps { syncCrown() } }
        .onChange(of: crown) { _, value in
            switch field {
            case .weight where abs(value - state.weight) > 0.001: model.setWeightLocal(value)
            case .reps where Int(value) != state.reps: model.setAmountLocal(value)
            default: break
            }
        }
    }

    private var previous: String {
        guard let last = state.lastTime else { return "No previous" }
        return "Previous: " + (last.hasPrefix("last ") ? String(last.dropFirst(5)) : last)
    }

    private func syncCrown() {
        let value = field == .weight ? state.weight : Double(state.reps)
        if abs(value - crown) > 0.001 { crown = value }
    }

    private func box(title: String, value: String, field f: Field, id: String) -> some View {
        Button { field = f } label: {
            VStack(spacing: 0) {
                Text(title).font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                Text(value)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .stroke(field == f ? Color.liftGreen : Color.white.opacity(0.25), lineWidth: field == f ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityIdentifier(id)
    }
}

/// Every set logged: back to fix one, add more, or finish.
private struct AllDonePage: View {
    @Environment(WatchModel.self) private var model
    let state: WatchState

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill").font(.title2).foregroundStyle(Color.liftGreen)
                Text(state.totalSets == 0 ? "No exercises yet" : "All sets done").font(.headline)
                if state.totalSets > 0 {
                    Button("Add a set") { model.addSetLocal() }.font(.footnote)
                }
                NavigationLink("Add exercise") { ExercisePicker() }.font(.footnote)
                if state.canBack == true {
                    Button("Back to the last set") { model.moveLocal(by: -1) }.font(.footnote)
                }
                if state.totalSets > 0 { FinishButton() }
            }
        }
    }
}

/// Swipe up from a set: RPE and another set, so the set screen holds only the numbers.
private struct ThisSetPage: View {
    @Environment(WatchModel.self) private var model
    let state: WatchState
    @Binding var page: Int

    var body: some View {
        VStack(spacing: 8) {
            Text("This set").font(.headline)
            Button(state.rpe.map { "RPE \(RPE.format($0))" } ?? "RPE") { model.cycleRPELocal() }
                .accessibilityIdentifier("rpe")
                .disabled(!state.hasSet)
            Button("+ set") {
                model.addSetLocal()
                withAnimation { page = 0 }   // the new set is up next: show it
            }
                .accessibilityIdentifier("addSet")
            NavigationLink("Add exercise") { ExercisePicker() }
                .font(.footnote)
        }
    }
}

/// Discard needs a second tap, inline, never a popup.
struct DiscardButton: View {
    @Environment(WatchModel.self) private var model
    @State private var confirm = false

    var body: some View {
        Button(confirm ? "Tap again to discard" : "Discard") {
            if confirm { model.discardLocal() } else { confirm = true }
        }
        .font(.footnote)
        .foregroundStyle(confirm ? .red : .secondary)
        .frame(maxWidth: .infinity)
        .task(id: confirm) {
            guard confirm else { return }
            try? await Task.sleep(for: .seconds(3))
            confirm = false
        }
    }
}
