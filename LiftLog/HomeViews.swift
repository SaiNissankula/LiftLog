import SwiftData
import SwiftUI

/// Outside a workout: plain tabs and list/detail. On the closed screen the system moves
/// the tab bar to the trailing edge; held wide it becomes a sidebar.
struct HomeView: View {
    var body: some View {
        TabView {
            Tab("Start", systemImage: "play.circle.fill") { StartView() }
            Tab("Routines", systemImage: "list.bullet.rectangle") { RoutinesView() }
            Tab("History", systemImage: "clock.arrow.circlepath") { HistoryView() }
            Tab("Settings", systemImage: "gearshape") { SettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

// MARK: - Start

/// Held wide, Start is two panes like the workout: what to start on the left,
/// your recent training on the right. Nothing stretches across the fold.
struct StartView: View {
    @Environment(\.horizontalSizeClass) private var hSize

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let wide = geo.size.width > geo.size.height * 1.05 && hSize == .regular
                if wide {
                    HStack(spacing: 0) {
                        StartList(showRecent: false)
                            .frame(width: geo.size.width / 2)
                        RecentPanel()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(.secondarySystemBackground))
                    }
                } else {
                    StartList(showRecent: true)
                }
            }
            .navigationTitle("LiftLog")
            .navigationDestination(for: Workout.self) { WorkoutDetail(workout: $0) }
        }
    }
}

struct StartList: View {
    @Environment(WorkoutSession.self) private var session
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    let showRecent: Bool

    var body: some View {
        List {
            Section {
                Button {
                    session.startEmpty()
                } label: {
                    Label("Start empty workout", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .padding(.vertical, 6)
                }
            }
            Section("Routines") {
                if routines.isEmpty {
                    Text("Make a routine in the Routines tab to start one in a tap.")
                        .foregroundStyle(.secondary)
                }
                ForEach(routines) { r in
                    Button {
                        session.start(routine: r)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name).font(.headline).foregroundStyle(.primary)
                                Text(r.orderedItems.compactMap { $0.exercise?.name }.joined(separator: ", "))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                if let d = r.lastPerformed {
                                    Text("Last done \(d.formatted(.relative(presentation: .named)))")
                                        .font(.caption2).foregroundStyle(.tertiary)
                                }
                            }
                            Spacer()
                            Image(systemName: "play.fill").foregroundStyle(Color.liftGreen)
                        }
                    }
                    .tint(.primary)
                }
            }
            if showRecent {
                Section { RecentPanel.Content() }
            }
        }
    }
}

/// This week's numbers, the last workout and recent PRs.
struct RecentPanel: View {
    var body: some View {
        ScrollView {
            Content().padding(24)
        }
    }

    struct Content: View {
        @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
        private var history: [Workout]
        @Query(sort: \PersonalRecord.achievedAt, order: .reverse) private var records: [PersonalRecord]

        var body: some View {
            let weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
            let week = history.filter { $0.startedAt >= weekStart }
            VStack(alignment: .leading, spacing: 20) {
                Text("This week").font(.title2.bold())
                HStack(spacing: 28) {
                    stat("Workouts", "\(week.count)")
                    stat("Sets", "\(week.reduce(0) { $0 + $1.completedSets.filter { $0.kind.counts }.count })")
                    stat("Volume", "\(Units.format(week.reduce(0) { $0 + $1.volume }.rounded())) \(Units.symbol)")
                }
                if let last = history.first {
                    NavigationLink(value: last) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Last workout").font(.caption.weight(.heavy)).foregroundStyle(Color.liftGreen)
                            WorkoutRow(workout: last)
                            ForEach(last.ordered) { we in
                                let best = we.completedSets.filter { $0.kind.counts }.max { $0.e1RM < $1.e1RM }
                                HStack {
                                    Text(we.name)
                                    Spacer()
                                    Text("\(we.completedSets.count) sets · best \(best?.label ?? "–")")
                                        .monospacedDigit().foregroundStyle(.secondary)
                                }
                                .font(.subheadline)
                            }
                        }
                        .padding(14)
                        .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("No workouts yet. Your last session and PRs show up here.")
                        .foregroundStyle(.secondary)
                }
                let recent = records.filter { $0.setEntry?.workoutExercise?.workout?.endedAt != nil }.prefix(6)
                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Recent PRs").font(.headline)
                        ForEach(Array(recent)) { r in
                            Label("\(r.exercise?.name ?? ""): \(r.kind.label) \(Units.format(r.value.rounded())) \(Units.symbol)",
                                  systemImage: "trophy.fill")
                                .labelStyle(TrophyLabel())
                                .font(.subheadline)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private func stat(_ title: String, _ value: String) -> some View {
            VStack(alignment: .leading) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.title2.bold().monospacedDigit())
            }
        }
    }
}

// MARK: - Routines

struct RoutinesView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @State private var selection: Routine?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(routines) { r in
                    NavigationLink(value: r) {
                        VStack(alignment: .leading) {
                            Text(r.name.isEmpty ? "Untitled" : r.name).font(.headline)
                            Text("\(r.orderedItems.count) exercises").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in
                    for i in idx { context.delete(routines[i]) }
                    try? context.save()
                }
            }
            .navigationTitle("Routines")
            .toolbar {
                Button {
                    let r = Routine(name: "New routine")
                    context.insert(r)
                    try? context.save()
                    selection = r
                } label: { Label("New routine", systemImage: "plus") }
            }
        } detail: {
            if let r = selection {
                RoutineEditor(routine: r)
            } else {
                ContentUnavailableView("Pick a routine", systemImage: "list.bullet.rectangle")
            }
        }
    }
}

struct RoutineEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @Bindable var routine: Routine
    @State private var showPicker = false

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $routine.name).font(.headline)
                Button {
                    session.start(routine: routine)
                } label: {
                    Label("Start this routine", systemImage: "play.fill")
                }
                .disabled(routine.orderedItems.isEmpty)
            }
            Section("Exercises") {
                ForEach(routine.orderedItems) { item in
                    RoutineItemRow(item: item, routine: routine)
                }
                .onMove { from, to in
                    var list = routine.orderedItems
                    list.move(fromOffsets: from, toOffset: to)
                    for (i, it) in list.enumerated() { it.order = i }
                    try? context.save()
                }
                .onDelete { idx in
                    let list = routine.orderedItems
                    for i in idx { context.delete(list[i]) }
                    try? context.save()
                }
                Button { showPicker = true } label: { Label("Add exercises", systemImage: "plus") }
            }
        }
        .navigationTitle(routine.name)
        .toolbar { EditButton() }
        .sheet(isPresented: $showPicker) {
            ExercisePicker { picked in
                var order = (routine.orderedItems.last?.order ?? -1) + 1
                for ex in picked {
                    let item = RoutineExercise(exercise: ex, order: order)
                    item.routine = routine
                    context.insert(item)
                    order += 1
                }
                try? context.save()
            }
        }
    }
}

struct RoutineItemRow: View {
    @Environment(\.modelContext) private var context
    @Bindable var item: RoutineExercise
    let routine: Routine

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.exercise?.name ?? "Exercise").font(.headline)
                if item.supersetGroup != nil {
                    Text("SS").font(.caption2.weight(.heavy))
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.25), in: .capsule)
                }
                Spacer()
                Menu {
                    Button(item.supersetGroup == nil ? "Superset with next" : "Remove superset") { toggleSuperset() }
                    Menu("Target RPE") {
                        Button("None") { item.targetRPE = nil }
                        ForEach(RPE.values, id: \.self) { v in Button(RPE.format(v)) { item.targetRPE = v } }
                    }
                } label: { Image(systemName: "ellipsis.circle") }
            }
            Stepper("\(item.targetSets) sets", value: $item.targetSets, in: 1...10)
            Stepper("Reps \(item.repRangeLabel)", onIncrement: {
                if item.repLow == item.repHigh { item.repHigh += 2 } else { item.repLow += 1; item.repHigh += 1 }
            }, onDecrement: {
                if item.repLow > 1 { item.repLow -= 1; item.repHigh = max(item.repLow, item.repHigh - 1) }
            })
            Stepper("Rest \(TimeInterval(item.restSeconds).clock)", value: $item.restSeconds, in: 0...600, step: 15)
            if let r = item.targetRPE {
                Text("Target RPE \(RPE.format(r))").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func toggleSuperset() {
        let list = routine.orderedItems
        if let g = item.supersetGroup {
            for i in list where i.supersetGroup == g { i.supersetGroup = nil }
        } else if let idx = list.firstIndex(where: { $0 === item }), idx + 1 < list.count {
            let g = (list.compactMap(\.supersetGroup).max() ?? 0) + 1
            item.supersetGroup = g
            list[idx + 1].supersetGroup = g
        }
        try? context.save()
    }
}

// MARK: - History

struct HistoryView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var workouts: [Workout]
    @State private var selection: Workout?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(workouts) { w in
                    NavigationLink(value: w) { WorkoutRow(workout: w) }
                }
                .onDelete { idx in
                    for i in idx { context.delete(workouts[i]) }
                    try? context.save()
                }
            }
            .overlay {
                if workouts.isEmpty {
                    ContentUnavailableView("No workouts yet", systemImage: "clock",
                                           description: Text("Finished workouts show up here."))
                }
            }
            .navigationTitle("History")
        } detail: {
            if let w = selection {
                WorkoutDetail(workout: w)
            } else {
                ContentUnavailableView("Pick a workout", systemImage: "clock")
            }
        }
    }
}

struct WorkoutRow: View {
    let workout: Workout
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(workout.name).font(.headline)
                if !workout.prs.isEmpty {
                    Image(systemName: "trophy.fill").foregroundStyle(.yellow).font(.caption)
                }
            }
            Text(workout.startedAt.formatted(date: .abbreviated, time: .shortened))
                .font(.caption).foregroundStyle(.secondary)
            Text("\(workout.duration.clock) · \(Units.format(workout.volume.rounded())) \(Units.symbol) · \(workout.ordered.count) exercises")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct WorkoutDetail: View {
    @Bindable var workout: Workout

    var body: some View {
        List {
            Section {
                LabeledContent("Date", value: workout.startedAt.formatted(date: .complete, time: .shortened))
                LabeledContent("Duration", value: workout.duration.clock)
                LabeledContent("Volume", value: "\(Units.format(workout.volume.rounded())) \(Units.symbol)")
                TextField("Notes", text: $workout.notes, axis: .vertical)
            }
            ForEach(workout.ordered) { we in
                Section(we.name) {
                    ForEach(we.orderedSets) { s in
                        HStack {
                            Text(s.kind == .working ? "\(we.workingNumber(of: s) ?? 0)" : s.kind.short)
                                .frame(width: 24, alignment: .leading)
                                .foregroundStyle(s.kind == .warmup ? .orange : .secondary)
                            Text(s.label + " \(Units.symbol)").monospacedDigit()
                            if let r = s.rpe { Text("@\(RPE.format(r))").foregroundStyle(.secondary) }
                            Spacer()
                            if !(s.records ?? []).isEmpty {
                                Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                            }
                            if s.kind.counts {
                                Text("e1RM \(Units.format(s.e1RM.rounded()))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(workout.name)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @AppStorage("unit") private var unit: WeightUnit = .lb
    @State private var plates: [PlateSpec] = PlateInventory.plates

    var body: some View {
        NavigationSplitView {
            List {
                NavigationLink("Units and plates") { unitsForm }
                NavigationLink("Exercises") { ExerciseLibrary() }
            }
            .navigationTitle("Settings")
        } detail: {
            unitsForm
        }
    }

    private var unitsForm: some View {
            Form {
                Section {
                    Picker("Units", selection: $unit) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("Switching units relabels numbers; it does not convert logged weights.")
                }
                Section {
                    ForEach($plates) { $p in
                        Stepper("\(Units.format(p.size)) \(unit.rawValue): \(p.pairs) pair\(p.pairs == 1 ? "" : "s")",
                                value: $p.pairs, in: 0...12)
                    }
                } header: {
                    Text("Your gym's plates")
                } footer: {
                    Text("The plate loader only uses plates you have.")
                }
            }
            .navigationTitle("Units and plates")
            .onChange(of: plates) { _, new in PlateInventory.plates = new }
            .onChange(of: unit) { _, _ in plates = PlateInventory.plates }
    }
}

struct ExerciseLibrary: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @State private var editing: Exercise?

    var body: some View {
        List {
            ForEach(filtered) { ex in
                Button {
                    editing = ex
                } label: {
                    VStack(alignment: .leading) {
                        Text(ex.name).foregroundStyle(.primary)
                        Text("\(ex.equipment.label) · \(ex.primaryMuscle)").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .searchable(text: $search)
        .navigationTitle("Exercises")
        .toolbar {
            Button {
                let ex = Exercise(name: "", equipment: .barbell, primary: ["Chest"], isCustom: true)
                context.insert(ex)
                editing = ex
            } label: { Label("New exercise", systemImage: "plus") }
        }
        .sheet(item: $editing) { ExerciseEditor(exercise: $0) }
    }

    private var filtered: [Exercise] {
        search.isEmpty ? exercises : exercises.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }
}

enum Muscles {
    static let all = ["Chest", "Back", "Shoulders", "Biceps", "Triceps", "Forearms", "Quads",
                      "Hamstrings", "Glutes", "Calves", "Abs", "Other"]
}

struct ExerciseEditor: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Bindable var exercise: Exercise

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $exercise.name)
                Picker("Equipment", selection: Binding(get: { exercise.equipment }, set: { exercise.equipment = $0 })) {
                    ForEach(Equipment.allCases) { Text($0.label).tag($0) }
                }
                Picker("Main muscle", selection: Binding(
                    get: { exercise.primaryMuscle },
                    set: { exercise.primaryMuscles = [$0] })) {
                    ForEach(Muscles.all, id: \.self) { Text($0).tag($0) }
                }
                if exercise.equipment == .barbell {
                    Stepper("Bar \(Units.format(exercise.barWeight)) \(Units.symbol)",
                            value: $exercise.barWeight, in: 0...100, step: Units.current.smallestJump)
                }
                Stepper("Rest \(TimeInterval(exercise.defaultRestSeconds).clock)",
                        value: $exercise.defaultRestSeconds, in: 0...600, step: 15)
                Section("Your cues (shown before each set)") {
                    TextField("e.g. Squeeze shoulder blades, drive feet", text: $exercise.cues, axis: .vertical)
                }
            }
            .navigationTitle(exercise.name.isEmpty ? "New exercise" : exercise.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if exercise.name.trimmingCharacters(in: .whitespaces).isEmpty {
                            context.delete(exercise)
                        }
                        try? context.save()
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Tall-first sheet: search, tap to select several, add.
struct ExercisePicker: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @State private var picked: [Exercise] = []
    @State private var creating: Exercise?
    @State private var lastCreated: Exercise?
    let onPick: ([Exercise]) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(groups, id: \.0) { muscle, list in
                    Section(muscle) {
                        ForEach(list) { ex in
                            Button {
                                if let i = picked.firstIndex(where: { $0 === ex }) { picked.remove(at: i) }
                                else { picked.append(ex) }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(ex.name).foregroundStyle(.primary)
                                        Text(ex.equipment.label).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if let i = picked.firstIndex(where: { $0 === ex }) {
                                        Text("\(i + 1)")
                                            .font(.caption.bold())
                                            .frame(width: 24, height: 24)
                                            .background(Color.liftGreen, in: .circle)
                                            .foregroundStyle(.black)
                                    }
                                }
                            }
                            .tint(.primary)
                        }
                    }
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
            .navigationTitle("Add exercises")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(picked.isEmpty ? "Add" : "Add (\(picked.count))") {
                        onPick(picked)
                        dismiss()
                    }
                    .disabled(picked.isEmpty)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button {
                        let ex = Exercise(name: search, equipment: .barbell, primary: ["Other"], isCustom: true)
                        ex.barWeight = Units.current.defaultBar
                        context.insert(ex)
                        lastCreated = ex
                        creating = ex
                    } label: { Label("New exercise", systemImage: "plus") }
                }
            }
            .sheet(item: $creating, onDismiss: {
                if let ex = lastCreated, ex.modelContext != nil, !ex.name.isEmpty, !picked.contains(where: { $0 === ex }) {
                    picked.append(ex)
                }
            }) { ExerciseEditor(exercise: $0) }
        }
    }

    private var groups: [(String, [Exercise])] {
        let list = search.isEmpty ? exercises : exercises.filter { $0.name.localizedCaseInsensitiveContains(search) }
        let dict = Dictionary(grouping: list, by: \.primaryMuscle)
        return dict.sorted { $0.key < $1.key }
    }
}
