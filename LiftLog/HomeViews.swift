import SwiftData
import SwiftUI

/// Outside a workout: plain tabs and list/detail. On the closed screen the system moves
/// the tab bar to the trailing edge; held wide it becomes a sidebar.
struct HomeView: View {
    @Environment(ProgramInbox.self) private var inbox

    var body: some View {
        @Bindable var inbox = inbox
        TabView(selection: $inbox.selectedTab) {
            Tab("Start", systemImage: "play.circle.fill", value: HomeTab.start) { StartView() }
            Tab("Routines", systemImage: "list.bullet.rectangle", value: HomeTab.routines) { RoutinesView() }
            Tab("History", systemImage: "clock.arrow.circlepath", value: HomeTab.history) { HistoryView() }
            Tab("Settings", systemImage: "gearshape", value: HomeTab.settings) { SettingsView() }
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
    @Query(sort: \Routine.createdAt) private var allRoutines: [Routine]
    @Query(filter: #Predicate<Program> { $0.isActive }, sort: \Program.createdAt, order: .reverse)
    private var active: [Program]
    let showRecent: Bool

    /// With a program, the routines in its cycle live on its card; the rest list below it.
    private var routines: [Routine] {
        guard let p = active.first else { return allRoutines }
        let inProgram = Set(p.routines.map(\.persistentModelID))
        return allRoutines.filter { !inProgram.contains($0.persistentModelID) }
    }

    var body: some View {
        List {
            ClipWelcomeCard()
            ProgramCard()
            Section {
                Button {
                    session.startEmpty()
                } label: {
                    Label("Start empty workout", systemImage: "plus.circle.fill")
                        .font(.headline)
                        .padding(.vertical, 6)
                }
            }
            Section(active.isEmpty ? "Routines" : "Other routines") {
                if allRoutines.isEmpty {
                    Text("Make a routine in the Routines tab to start one in a tap.")
                        .foregroundStyle(.secondary)
                } else if active.isEmpty {
                    Text("Set up a program in the Routines tab and the next workout waits here.")
                        .font(.footnote).foregroundStyle(.secondary)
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
        @Query(filter: #Predicate<Program> { $0.isActive }, sort: \Program.createdAt, order: .reverse)
        private var active: [Program]

        var body: some View {
            let weekStart = Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
            let week = history.filter { $0.startedAt >= weekStart }
            VStack(alignment: .leading, spacing: 20) {
                if let program = active.first, !program.cycle.isEmpty {
                    // With a program, the rolling 7 days against the plan replace the calendar week.
                    ProgramBalance(program: program, history: Array(history.prefix(60)))
                } else {
                    Text("This week").font(.title2.bold())
                    HStack(spacing: 28) {
                        stat("Workouts", "\(week.count)")
                        stat("Sets", "\(week.reduce(0) { $0 + $1.ordered.reduce(0) { $0 + $1.completedSetCount } })")
                        stat("Volume", "\(Units.format(week.reduce(0) { $0 + $1.volume }.rounded())) \(Units.symbol)")
                    }
                }
                if let last = history.first {
                    NavigationLink(value: last) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Last workout").font(.caption.weight(.heavy)).foregroundStyle(Color.liftGreen)
                            WorkoutRow(workout: last)
                            ForEach(last.ordered) { we in
                                let best = we.completedSets.filter { $0.kind.counts }.max { $0.score < $1.score }
                                HStack {
                                    Text(we.name)
                                    Spacer()
                                    Text("\(we.completedSetCount) sets · best \(best?.label ?? "–")")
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
                            Label("\(r.exercise?.name ?? ""): \(r.kind.label) \(r.valueText)",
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

/// What the Routines list can show on the right.
enum RoutinesPick: Hashable {
    case routine(Routine)
    case program(Program)
}

struct RoutinesView: View {
    @Environment(\.modelContext) private var context
    @Environment(ProgramInbox.self) private var inbox
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @Query(sort: \Program.createdAt) private var programs: [Program]
    @State private var selection: RoutinesPick?
    @State private var query = ""

    private func matches(_ name: String) -> Bool {
        query.isEmpty || name.localizedCaseInsensitiveContains(query)
    }

    var body: some View {
        // Program → Routines: each program with its routines under it, then routines in no program.
        let inPrograms = Set(programs.flatMap { $0.routines.map(\.persistentModelID) })
        let loose = routines.filter { !inPrograms.contains($0.persistentModelID) && matches($0.name) }
        NavigationSplitView {
            List(selection: $selection) {
                PendingProgramImportSection { imported in
                    selection = .program(imported)
                }
                Section("Programs") {
                    ForEach(programs) { p in
                        let nested = p.routines.filter { matches($0.name) }
                        if matches(p.name) || !nested.isEmpty {
                            NavigationLink(value: RoutinesPick.program(p)) { ProgramRow(program: p) }
                                .contextMenu {
                                    ProgramShareButton(program: p)
                                    Divider()
                                    Button("Delete", role: .destructive) {
                                        if selection == .program(p) { selection = nil }
                                        context.delete(p)
                                        context.saveOrReport()
                                        ProgramSnapshotStore.sync(from: context)
                                    }
                                }
                                .swipeActions {
                                    Button("Delete", role: .destructive) {
                                        if selection == .program(p) { selection = nil }
                                        context.delete(p)
                                        context.saveOrReport()
                                        ProgramSnapshotStore.sync(from: context)
                                    }
                                }
                            ForEach(matches(p.name) ? p.routines : nested) { r in
                                NavigationLink(value: RoutinesPick.routine(r)) { routineRow(r).padding(.leading, 18) }
                                    .contextMenu { RoutineShareLink(routine: r) }
                            }
                        }
                    }
                    if query.isEmpty {
                        Button {
                            let p = Program.make(named: "New program", in: context)
                            if programs.allSatisfy({ !$0.isActive }) { p.activate(in: context) }
                            context.saveOrReport()
                            ProgramSnapshotStore.sync(from: context)
                            selection = .program(p)
                        } label: { Label("New program", systemImage: "plus") }
                    }
                }
                if !loose.isEmpty || programs.isEmpty {
                Section(programs.isEmpty ? "Routines" : "Not in a program") {
                    ForEach(loose) { r in
                        NavigationLink(value: RoutinesPick.routine(r)) { routineRow(r) }
                            .contextMenu { RoutineShareLink(routine: r) }
                            .swipeActions {
                                Button("Delete", role: .destructive) {
                                    context.delete(r)
                                    context.saveOrReport()
                                    ProgramSnapshotStore.sync(from: context)
                                }
                            }
                    }
                }
                }
            }
            .searchable(text: $query, prompt: "Search routines and programs")
            .navigationTitle("Routines")
            .toolbar {
                Button {
                    let r = Routine(name: "New routine")
                    context.insert(r)
                    context.saveOrReport()
                    selection = .routine(r)
                } label: { Label("New routine", systemImage: "plus") }
            }
        } detail: {
            switch selection {
            case .routine(let r):
                NavigationStack { RoutineEditor(routine: r) }
                    .id(r.persistentModelID)
            case .program(let p):
                NavigationStack { ProgramEditor(program: p) }
                    .id(p.persistentModelID)
            case nil:
                if let pending = inbox.pending {
                    NavigationStack { SharedProgramPreviewView(program: pending) }
                } else {
                    ContentUnavailableView("Pick a program or routine", systemImage: "list.bullet.rectangle")
                }
            }
        }
        .onChange(of: inbox.pending) { _, pending in
            if pending != nil { selection = nil }
        }
    }

    private func routineRow(_ r: Routine) -> some View {
        VStack(alignment: .leading) {
            Text(r.name.isEmpty ? "Untitled" : r.name).font(.headline)
            Text("\(r.orderedItems.count) exercises").font(.caption).foregroundStyle(.secondary)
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
                    routine.move(fromOffsets: from, toOffset: to)
                    context.saveOrReport()
                }
                .onDelete { idx in
                    let list = routine.orderedItems
                    for i in idx { routine.remove(list[i], in: context) }
                    context.saveOrReport()
                }
                Button { showPicker = true } label: { Label("Add exercises", systemImage: "plus") }
            }
        }
        .navigationTitle(routine.name)
        .toolbar {
            RoutineShareLink(routine: routine)
            EditButton()
        }
        .navigationDestination(isPresented: $showPicker) {
            ExercisePicker(onClose: { showPicker = false }) { picked in
                for ex in picked { routine.insert(ex, in: context) }
                context.saveOrReport()
            }
            .toolbar(.hidden, for: .navigationBar)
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
        routine.toggleSuperset(item)
        context.saveOrReport()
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
                    context.saveOrReport()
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
    @Environment(\.modelContext) private var context
    @Bindable var workout: Workout
    @State private var savedRoutine = false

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
                            Text((s.kind == .working ? "\(we.workingNumber(of: s) ?? 0)" : s.kind.short) + (s.side?.rawValue ?? ""))
                                .frame(width: 30, alignment: .leading)
                                .foregroundStyle(s.kind == .warmup ? .orange : .secondary)
                            Text(s.fullLabel).monospacedDigit()
                            if let r = s.rpe { Text("@\(RPE.format(r))").foregroundStyle(.secondary) }
                            Spacer()
                            if !(s.records ?? []).isEmpty {
                                Image(systemName: "trophy.fill").foregroundStyle(.yellow)
                            }
                            if s.kind.counts, !s.isDistance {
                                Text("e1RM \(Units.format(s.e1RM.rounded()))")
                                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(workout.name)
        .toolbar {
            Button {
                _ = workout.makeRoutine(in: context)
                Feedback.success()
                withAnimation(.snappy(duration: 0.22)) { savedRoutine = true }
            } label: {
                Label(savedRoutine ? "Saved as routine" : "Save as routine",
                      systemImage: savedRoutine ? "checkmark" : "square.and.arrow.down.on.square")
            }
            .disabled(savedRoutine)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("unit") private var unit: WeightUnit = .lb
    @AppStorage("sounds") private var sounds = true
    @AppStorage("haptics") private var haptics = true
    @State private var plates: [PlateSpec] = PlateInventory.plates

    var body: some View {
        NavigationSplitView {
            List {
                NavigationLink("Units, plates and feedback") { unitsForm }
                NavigationLink("Exercises") { ExerciseLibrary() }
                NavigationLink("Import and export") { DataTransferView() }
                Section {
                    LabeledContent("iCloud sync", value: CloudSync.enabled ? SyncMonitor.shared.summary : "Off in this build")
                } footer: {
                    Text(CloudSync.enabled
                         ? "Workouts sync to your other devices through your private iCloud. Nobody else can see them."
                         : "Sync is on in App Store builds. Export a CSV to back up.")
                }
                Section {
                    Link("Privacy Policy", destination: URL(string: "https://github.com/SaiNissankula/LiftLog/blob/main/docs/privacy.md")!)
                }
            }
            .navigationTitle("Settings")
        } detail: {
            unitsForm
        }
    }

    private var unitsForm: some View {
            Form {
                Section {
                    // Converts what's logged and tells your other devices (#65).
                    Picker("Units", selection: Binding(get: { unit }, set: { new in
                        UnitSync.choose(new, in: context)
                        context.saveOrReport()
                    })) {
                        ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text("Switching converts everything you've logged, on all your devices.")
                }
                Section {
                    Toggle("Sounds", isOn: $sounds)
                    Toggle("Haptics", isOn: $haptics)
                } footer: {
                    Text("Sounds follow the silent switch and play over your music.")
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
                NavigationLink {
                    ExerciseDetail(exercise: ex)
                } label: {
                    VStack(alignment: .leading) {
                        Text(ex.name).foregroundStyle(.primary)
                        Text("\(ex.equipmentLabel) · \(ex.primaryMuscle)").font(.caption).foregroundStyle(.secondary)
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
                if exercise.equipment.isHandWeight {
                    Picker("Bells", selection: $exercise.singleBell) {
                        Text("Pair").tag(false)
                        Text("Single").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                if exercise.equipment == .machine {
                    Toggle("Loaded with plates", isOn: $exercise.plateLoaded)
                }
                if exercise.usesStack {
                    Stepper("Stack plates \(Units.format(exercise.stackIncrement)) \(Units.symbol)",
                            value: Binding(get: { exercise.stackIncrement }, set: { exercise.stackStep = $0 }),
                            in: 1...50, step: Units.current == .lb ? 2.5 : 1.25)
                }
                if exercise.equipment == .barbell || exercise.usesPlates {
                    Stepper("\(exercise.equipment == .barbell ? "Bar" : "Sled") \(Units.format(exercise.barWeight)) \(Units.symbol)",
                            value: $exercise.barWeight, in: 0...200, step: Units.current.smallestJump)
                }
                Toggle("Log left and right separately", isOn: $exercise.unilateral)
                if exercise.unilateral {
                    Stepper(exercise.sideRestSeconds == 0 ? "Between sides: no rest"
                                : "Between sides \(TimeInterval(exercise.sideRestSeconds).clock)",
                            value: $exercise.sideRestSeconds, in: 0...180, step: 5)
                }
                Picker("Log", selection: Binding(get: { exercise.tracking }, set: { exercise.tracking = $0 })) {
                    Text("Weight × reps").tag(Tracking.reps)
                    Text("Weight × distance").tag(Tracking.distance)
                }
                Stepper("Rest \(TimeInterval(exercise.defaultRestSeconds).clock)",
                        value: $exercise.defaultRestSeconds, in: 0...600, step: 15)
                if exercise.equipment.isHandWeight {
                    Section {} footer: {
                        Text(exercise.singleBell
                             ? "Log the weight of the one bell. Volume counts it once."
                             : "Log the weight of one bell. Volume counts both, so 2 × 50 lb × 10 reps is 1,000 lb.")
                    }
                }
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
                        context.saveOrReport()
                        dismiss()
                    }
                }
            }
        }
    }
}

/// Tall-first sheet: search, tap to select several, add.
/// One screen to add exercises: tap rows to select (numbered in the order they will be added),
/// then the big Add button at the bottom. Typing a name that does not exist offers to create it
/// right there. Used as a sheet in one column and inside the right pane when wide.
struct ExercisePicker: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    @State private var search = ""
    @State private var muscle: String? = nil
    @State private var picked: [Exercise] = []
    @FocusState private var searchFocused: Bool
    var title = "Add exercises"
    var onClose: () -> Void
    let onPick: ([Exercise]) -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            searchBar
            muscleChips
            Divider()
            List {
                if let name = newName {
                    Section {
                        createRow(name)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }
                if search.isEmpty && muscle == nil && !recent.isEmpty {
                    Section("Recent") {
                        ForEach(recent) { row($0) }
                    }
                }
                ForEach(groups, id: \.0) { group, list in
                    Section(group) {
                        ForEach(list) { row($0) }
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { addBar }
    }

    // MARK: Pieces

    private var header: some View {
        HStack {
            Button("Cancel") {
                Feedback.tap()
                onClose()
            }
            Spacer()
            Text(title).font(.headline)
            Spacer()
            // Second way to commit, mirrored opposite Cancel. Hidden until something is picked.
            Button {
                commit()
            } label: {
                Text("Add\(picked.isEmpty ? "" : " \(picked.count)")")
                    .font(.headline)
                    .contentTransition(.numericText())
            }
            .opacity(picked.isEmpty ? 0 : 1)
            .disabled(picked.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search or type a new exercise", text: $search)
                .focused($searchFocused)
                .submitLabel(.done)
                .autocorrectionDisabled()
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
        .padding(.horizontal, 16)
    }

    private var muscleChips: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip("All", selected: muscle == nil) { muscle = nil }
                ForEach(muscleNames, id: \.self) { m in
                    chip(m, selected: muscle == m) { muscle = (muscle == m ? nil : m) }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .scrollIndicators(.hidden)
    }

    private func chip(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Feedback.select()
            action()
        } label: {
            Text(label)
                .font(.subheadline.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(selected ? Color.liftGreen : Color(.tertiarySystemFill), in: .capsule)
                .foregroundStyle(selected ? Color.black : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func row(_ ex: Exercise) -> some View {
        let n = picked.firstIndex { $0 === ex }
        return Button {
            toggle(ex)
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .strokeBorder(n == nil ? Color.secondary.opacity(0.5) : Color.liftGreen, lineWidth: 2)
                    if let n {
                        Circle().fill(Color.liftGreen)
                        Text("\(n + 1)").font(.subheadline.bold()).foregroundStyle(.black)
                    }
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.name).font(.body.weight(n == nil ? .regular : .semibold))
                    Text(subtitle(ex)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .listRowBackground(n == nil ? Color.clear : Color.liftGreen.opacity(0.12))
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
    }

    private func createRow(_ name: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.liftGreen)
            VStack(alignment: .leading, spacing: 2) {
                Text("Create \u{201C}\(name)\u{201D}").font(.body.weight(.semibold))
                Text("Pick the equipment to create and select it").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Menu {
                ForEach(Equipment.allCases) { eq in
                    Button(eq.label) { create(name, eq) }
                }
            } label: {
                Text("Create")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Color.liftGreen, in: .capsule)
                    .foregroundStyle(.black)
            }
        }
    }

    /// The one place to commit. Empty: a quiet hint. Once something is picked, a big green
    /// button springs up, bounces on every pick and says exactly what will happen.
    private var addBar: some View {
        VStack(spacing: 8) {
            if picked.isEmpty {
                Label("Tap exercises to pick them", systemImage: "hand.tap")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
                    .transition(.opacity)
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        ForEach(Array(picked.enumerated()), id: \.element.persistentModelID) { i, ex in
                            Button {
                                toggle(ex)
                            } label: {
                                HStack(spacing: 4) {
                                    Text("\(i + 1). \(ex.name)").lineLimit(1)
                                    Image(systemName: "xmark").font(.caption2.bold())
                                }
                                .font(.caption)
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Color(.tertiarySystemFill), in: .capsule)
                            }
                            .buttonStyle(.plain)
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
                Button {
                    commit()
                } label: {
                    HStack(spacing: 10) {
                        Text(addLabel)
                            .contentTransition(.numericText())
                        Image(systemName: "arrow.right.circle.fill")
                            .font(.title2)
                    }
                    .font(.title3.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(.liftGreen)
                .foregroundStyle(.black)
                .shadow(color: Color.liftGreen.opacity(0.55), radius: 14, y: 4)
                .keyframeAnimator(initialValue: 1.0, trigger: picked.count) { view, scale in
                    view.scaleEffect(scale)
                } keyframes: { _ in
                    SpringKeyframe(1.06, duration: 0.12)
                    SpringKeyframe(1.0, duration: 0.18)
                }
                .padding(.horizontal, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.top, 10)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .animation(.spring(duration: 0.25, bounce: 0.25), value: picked.isEmpty)
    }

    private func commit() {
        guard !picked.isEmpty else { return }
        Feedback.success()
        onPick(picked)
        onClose()
    }

    private var addLabel: String {
        picked.count == 1 ? "Add 1 exercise" : "Add \(picked.count) exercises"
    }

    // MARK: Logic

    private func toggle(_ ex: Exercise) {
        Feedback.select()
        withAnimation(.snappy(duration: 0.2)) {
            if let i = picked.firstIndex(where: { $0 === ex }) { picked.remove(at: i) }
            else { picked.append(ex) }
        }
    }

    private func create(_ name: String, _ eq: Equipment) {
        let ex = Exercise(name: name, equipment: eq, primary: [muscle ?? Muscles.guess(name)], isCustom: true)
        ex.barWeight = eq == .barbell ? Units.current.defaultBar : 0
        let n = name.lowercased()
        if ["carry", "walk", "yoke"].contains(where: n.contains) { ex.tracking = .distance }
        if eq.isHandWeight, ["single", "one arm", "one-arm", "suitcase"].contains(where: n.contains) { ex.singleBell = true }
        if ["single", "one arm", "one-arm", "one leg", "one-leg", "bulgarian", "split squat", "lunge", "pistol"]
            .contains(where: n.contains) { ex.unilateral = true }
        context.insert(ex)
        context.saveOrReport()
        search = ""
        searchFocused = false
        toggle(ex)
    }

    private var trimmed: String { search.trimmingCharacters(in: .whitespaces) }

    /// Offer to create only when the typed name matches nothing exactly.
    private var newName: String? {
        let t = trimmed
        guard t.count >= 2 else { return nil }
        return exercises.contains { $0.name.caseInsensitiveCompare(t) == .orderedSame } ? nil : t
    }

    private var muscleNames: [String] {
        Array(Set(exercises.map(\.primaryMuscle))).sorted()
    }

    private var filtered: [Exercise] {
        exercises.filter {
            (muscle == nil || $0.primaryMuscle == muscle) &&
            (trimmed.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmed))
        }
    }

    /// Most recently done first, up to six.
    private var recent: [Exercise] {
        exercises
            .compactMap { ex in ex.finishedSessions.first?.workout.map { (ex, $0.startedAt) } }
            .sorted { $0.1 > $1.1 }
            .prefix(6)
            .map(\.0)
    }

    private func subtitle(_ ex: Exercise) -> String {
        var parts = [ex.equipmentLabel]
        if let last = ex.finishedSessions.first,
           let top = last.completedSets.filter({ $0.kind != .warmup }).max(by: { $0.score < $1.score }) {
            parts.append("last \(top.label)")
        }
        return parts.joined(separator: " · ")
    }

    private var groups: [(String, [Exercise])] {
        Dictionary(grouping: filtered, by: \.primaryMuscle).sorted { $0.key < $1.key }
    }
}
