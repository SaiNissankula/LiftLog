import SwiftData
import SwiftUI

extension Color {
    /// Rest days: a calm blue, apart from the green of training.
    /// Lighter in dark mode so it still reads on a dark background.
    static let restBlue = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.62, green: 0.76, blue: 1, alpha: 1)
        : UIColor(red: 0.17, green: 0.34, blue: 0.59, alpha: 1) })
    /// The brand green dark enough to read as text on white (4.5:1).
    static let liftGreenText = Color(red: 0.18, green: 0.49, blue: 0.2)
    /// Orange dark enough for small hint text.
    static let hintOrange = Color(red: 0.71, green: 0.33, blue: 0.04)
}

/// "today", "yesterday", "Mon", or "Nov 28".
func shortDay(_ date: Date, now: Date = Date()) -> String {
    let cal = Calendar.current
    let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: now)).day ?? 0
    switch days {
    case 0: return "today"
    case 1: return "yesterday"
    case 2..<7: return date.formatted(.dateTime.weekday(.abbreviated))
    default: return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

// MARK: - Start card

/// The active program, first on Start: progress, next up, the rest of the cycle, the overlap
/// hint, and the inline long-break and rest-day lines. No popups.
struct ProgramCard: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @Query(filter: #Predicate<Program> { $0.isActive }, sort: \Program.createdAt, order: .reverse)
    private var active: [Program]
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var history: [Workout]

    var body: some View {
        if let program = active.first, !program.cycle.isEmpty {
            Section {
                content(program)
                    .padding(.vertical, 6)
                    .onAppear {
                        program.rollOver()
                        context.saveOrReport()
                    }
            }
        }
    }

    private func content(_ program: Program) -> some View {
        let cycle = program.cycle
        let st = program.state()
        let next = st.next(in: cycle.count)
        let restNext = next.map { cycle[$0].isRest } ?? false
        let workout = program.nextWorkout
        let recent = Array(history.prefix(20))
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text((program.name.isEmpty ? "Program" : program.name).uppercased())
                    .font(.footnote.weight(.heavy)).foregroundStyle(Color.liftGreenText)
                Spacer()
                Text("Cycle \(program.cyclesCompleted + 1) · \(st.done.count) of \(cycle.count) done")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 4) {
                ForEach(cycle.indices, id: \.self) { i in
                    Capsule()
                        .fill(st.done.contains(i) ? Color.liftGreen
                              : (i == next && cycle[i].isRest) ? Color.restBlue.opacity(0.45)
                              : Color(.tertiarySystemFill))
                        .frame(height: 6)
                }
            }
            .accessibilityHidden(true)
            if let days = program.longBreak() {
                longBreak(program, days: days, next: workout?.title)
            }
            if restNext {
                restLine
            }
            if let slot = workout, let routine = slot.routine {
                nextButton(slot, routine, label: restNext ? "Next workout" : "Next up", recent: recent)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("THIS CYCLE · WORKOUTS IN ANY ORDER")
                    .font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    .padding(.bottom, 4)
                ForEach(cycle.indices, id: \.self) { i in
                    Divider()
                    row(cycle[i], index: i, state: st, next: next, nextWorkout: workout, recent: recent)
                }
            }
        }
    }

    private var restLine: some View {
        let last = history.first?.endedAt
        let today = last.map { Calendar.current.isDateInToday($0) } ?? false
        let trained = last.map { "Trained \(shortDay($0))" } ?? "No workouts yet"
        return HStack(spacing: 10) {
            Image(systemName: "bed.double.fill").foregroundStyle(Color.restBlue)
            VStack(alignment: .leading, spacing: 2) {
                Text(today ? "Rest is next" : "Rest suggested today").font(.headline)
                Text(today ? "Trained today · rest ticks off after a day off" : "\(trained) · training today steps over it")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.restBlue.opacity(0.1), in: .rect(cornerRadius: 14))
    }

    private func nextButton(_ slot: ProgramSlot, _ routine: Routine, label: String, recent: [Workout]) -> some View {
        Button {
            session.start(routine: routine, slot: slot)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(label).font(.caption).foregroundStyle(.secondary)
                    Text(routine.name).font(.title2.bold()).foregroundStyle(.primary)
                    Text(routine.orderedItems.compactMap { $0.exercise?.name }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    hint(routine, recent)
                }
                Spacer(minLength: 8)
                Image(systemName: "play.fill")
                    .font(.title2)
                    .foregroundStyle(.black)
                    .frame(width: 52, height: 52)
                    .background(Color.liftGreen, in: .circle)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .background(Color.liftGreen.opacity(0.12), in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(routine.orderedItems.isEmpty)
        .accessibilityLabel("Start \(routine.name)")
    }

    @ViewBuilder
    private func row(_ slot: ProgramSlot, index i: Int, state st: CycleState, next: Int?,
                     nextWorkout: ProgramSlot?, recent: [Workout]) -> some View {
        let done = st.done.contains(i)
        HStack(spacing: 10) {
            Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 18, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(slot.title)
                    .fontWeight(done || slot.isRest ? .regular : .semibold)
                    .foregroundStyle(slot.isRest ? Color.restBlue : done ? Color.secondary : Color.primary)
                if !done, let r = slot.routine, slot !== nextWorkout { hint(r, recent) }
            }
            Spacer()
            if done {
                Text(st.skipped.contains(i) ? "Skipped" : "Done \(st.doneAt[i].map { shortDay($0) } ?? "")")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(st.skipped.contains(i) ? Color.secondary : Color.liftGreenText)
            } else if slot.isRest {
                if i == next {
                    let trainedToday = history.first?.endedAt.map { Calendar.current.isDateInToday($0) } ?? false
                    Text(trainedToday ? "Next" : "Today").font(.caption.weight(.semibold)).foregroundStyle(Color.restBlue)
                }
            } else if slot === nextWorkout {
                Text("Next up").font(.caption).foregroundStyle(.secondary)
            } else if let r = slot.routine {
                Button("Start") { session.start(routine: r, slot: slot) }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.liftGreenText)
                    .buttonStyle(.borderless)
                    .disabled(r.orderedItems.isEmpty)
                    .accessibilityLabel("Start \(r.name)")
            }
        }
        .font(.subheadline)
        .padding(.vertical, 7)
    }

    @ViewBuilder
    private func hint(_ routine: Routine, _ recent: [Workout]) -> some View {
        if let text = routine.overlapHint(recent: recent) {
            Text(text).font(.caption).foregroundStyle(Color.hintOrange)
        }
    }

    private func longBreak(_ program: Program, days: Int, next: String?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(days) days since your last workout. Pick up\(next.map { " at \($0)" } ?? "") or start the cycle over?")
                .font(.subheadline)
            HStack {
                Button("Resume") {
                    program.resumeAfterBreak()
                    context.saveOrReport()
                }
                .buttonStyle(.borderedProminent)
                .tint(.liftGreen)
                .foregroundStyle(.black)
                Button("Restart cycle") {
                    program.restartCycle()
                    context.saveOrReport()
                }
                .buttonStyle(.bordered)
            }
            .controlSize(.large)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.12), in: .rect(cornerRadius: 12))
    }
}

// MARK: - Ending early

/// Ending a program workout early: one inline choice, count it or keep it pending.
struct ProgramEndEarly: View {
    @Environment(WorkoutSession.self) private var session
    let workout: Workout

    var body: some View {
        let (logged, planned) = workout.loggedSets
        if let program = workout.programVersion?.program, logged < planned {
            let counts = session.countsForProgram
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text((program.name.isEmpty ? "Program" : program.name).uppercased())
                        .font(.footnote.weight(.heavy)).foregroundStyle(Color.liftGreenText)
                    Spacer()
                    Text("\(logged) of \(planned) sets logged").font(.caption).foregroundStyle(.secondary)
                }
                Picker("Does this workout count?", selection: Binding(get: { session.countsForProgram },
                                                                       set: { session.programChoice = $0 })) {
                    Text("Count it").tag(true)
                    Text("Keep pending").tag(false)
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                Text(counts ? "Ticks off \(workout.name) for this cycle."
                            : "\(workout.name) stays next up. Your sets are still saved to history.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
        }
    }
}

// MARK: - Routines tab

struct ProgramRow: View {
    let program: Program

    var body: some View {
        let rests = program.cycle.filter(\.isRest).count
        let workouts = program.cycle.count - rests
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(program.name.isEmpty ? "Untitled program" : program.name).font(.headline)
                if program.isActive {
                    Text("ACTIVE").font(.caption2.weight(.heavy))
                        .foregroundStyle(Color.liftGreenText)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.liftGreen.opacity(0.22), in: .capsule)
                }
            }
            Text(program.isActive
                 ? "\(workouts) workouts, \(rests) rest · \(program.progress.done) of \(program.cycle.count) done"
                 : "\(workouts) workouts, \(rests) rest")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ProgramEditor: View {
    @Environment(\.modelContext) private var context
    @Bindable var program: Program
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @State private var adding = false
    @State private var confirmRestart = false

    var body: some View {
        let cycle = program.cycle
        let st = program.isActive ? program.state() : CycleState()
        let full = cycle.count >= Program.maxSlots
        Form {
            Section {
                TextField("Name", text: $program.name).font(.headline)
                Toggle("Active program", isOn: Binding(get: { program.isActive }, set: { on in
                    if on { program.activate(in: context) } else { program.isActive = false }
                    context.saveOrReport()
                }))
                .tint(.liftGreen)
            } footer: {
                Text("One program is active at a time. Turning one on starts a fresh cycle.")
            }
            Section {
                ForEach(Array(cycle.enumerated()), id: \.element.persistentModelID) { i, slot in
                    HStack {
                        Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
                        if slot.isRest {
                            Label("Rest", systemImage: "bed.double").foregroundStyle(Color.restBlue)
                        } else {
                            Text(slot.title)
                        }
                        Spacer()
                        if st.done.contains(i) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.liftGreen)
                                .accessibilityLabel("Done this cycle")
                        }
                    }
                }
                .onMove { from, to in
                    program.move(fromOffsets: from, toOffset: to, in: context)
                    context.saveOrReport()
                }
                .onDelete { idx in
                    for i in idx.sorted(by: >) { program.remove(at: i, in: context) }
                    context.saveOrReport()
                }
                HStack(spacing: 20) {
                    Button(adding ? "Done adding" : "+ Add routine") { withAnimation { adding.toggle() } }
                        .foregroundStyle(Color.liftGreenText)
                        .disabled(full && !adding)
                    Button("+ Add rest day") {
                        program.addRest(in: context)
                        context.saveOrReport()
                    }
                    .foregroundStyle(Color.restBlue)
                    .disabled(full)
                }
                .buttonStyle(.borderless)
                .fontWeight(.semibold)
                if adding {
                    if routines.isEmpty {
                        Text("Make a routine first, then add it here.").foregroundStyle(.secondary)
                    }
                    ForEach(routines) { r in
                        Button {
                            program.add(r, in: context)
                            context.saveOrReport()
                        } label: {
                            HStack {
                                Image(systemName: "plus.circle.fill").foregroundStyle(Color.liftGreen)
                                Text(r.name.isEmpty ? "Untitled" : r.name).foregroundStyle(.primary)
                                Spacer()
                                Text("\(r.orderedItems.count) exercises").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(full)
                    }
                }
            } header: {
                Text("Cycle · \(cycle.count) of \(Program.maxSlots) slots")
            } footer: {
                Text("Up to \(Program.maxSlots) slots, rest days included. A routine can appear more than once. A rest day ticks itself off after a day with no workout; training steps over it. Edits apply from your next workout, and past workouts keep the version they ran.")
            }
            let plan = program.plannedSets
            if !plan.isEmpty {
                Section("Planned sets per cycle") {
                    Text(plan.map { "\($0.muscle) \($0.sets)" }.joined(separator: " · "))
                        .font(.subheadline)
                }
            }
            if program.isActive {
                Section {
                    LabeledContent("Cycles completed", value: "\(program.cyclesCompleted)")
                    if let p = program.plannedWorkoutsDone {
                        LabeledContent("Planned workouts done", value: "\(p.done) of \(p.planned)")
                    }
                    if let r = program.restsAsPlanned {
                        LabeledContent("Rests as planned", value: "\(r.taken) of \(r.planned)")
                    }
                    Button(confirmRestart ? "Tap again to restart the cycle" : "Restart cycle", role: .destructive) {
                        if confirmRestart {
                            program.restartCycle()
                            context.saveOrReport()
                            confirmRestart = false
                        } else {
                            confirmRestart = true
                        }
                    }
                    .fontWeight(confirmRestart ? .bold : .regular)
                    .disabled(st.done.isEmpty)
                    .task(id: confirmRestart) {
                        guard confirmRestart else { return }
                        try? await Task.sleep(for: .seconds(4))
                        confirmRestart = false
                    }
                } footer: {
                    Text("Restarting drops the workouts not done this cycle, which counts against planned workouts done. Your workouts stay in History.")
                }
            }
        }
        .navigationTitle(program.name.isEmpty ? "Program" : program.name)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ProgramShareButton(program: program)
            }
            ToolbarItem(placement: .topBarTrailing) {
                EditButton()
            }
        }
        .onChange(of: program.name) { ProgramSnapshotStore.sync(from: context) }
        .onChange(of: program.isActive) { ProgramSnapshotStore.sync(from: context) }
        .onDisappear {
            context.saveOrReport()
            ProgramSnapshotStore.sync(from: context)
        }
    }
}

// MARK: - Balance and adherence

/// With a program running, Start's training panel: adherence, then sets per muscle over the
/// last seven days next to what one cycle plans. Passive, with no nudges.
struct ProgramBalance: View {
    let program: Program
    let history: [Workout]
    var now = Date()

    var body: some View {
        let window = Program.lastSevenDays(now: now)
        let rows = program.balance(workouts: history, in: window)
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Last 7 days").font(.title2.bold())
                Text(range(window)).font(.subheadline).foregroundStyle(.secondary)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 28) { stats }
                VStack(alignment: .leading, spacing: 10) { stats }
            }
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Sets per muscle").font(.headline)
                        Spacer()
                        Text("last 7 days / planned per cycle").font(.caption).foregroundStyle(.secondary)
                    }
                    ForEach(rows, id: \.muscle) { row in
                        HStack(spacing: 10) {
                            Text(row.muscle).frame(width: 96, alignment: .leading)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color(.tertiarySystemFill))
                                    Capsule().fill(Color.liftGreen)
                                        .frame(width: g.size.width * share(row))
                                }
                            }
                            .frame(height: 10)
                            Text(row.planned > 0 ? "\(row.done) / \(row.planned)" : "\(row.done)")
                                .monospacedDigit().foregroundStyle(.secondary)
                                .frame(width: 56, alignment: .trailing)
                        }
                        .font(.subheadline)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(row.planned > 0
                            ? "\(row.muscle), \(row.done) sets in the last 7 days, \(row.planned) planned per cycle"
                            : "\(row.muscle), \(row.done) sets in the last 7 days, not in the plan")
                    }
                    Text("The plan is per cycle, and a cycle can run longer or shorter than a week.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
                .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 16))
            }
        }
    }

    @ViewBuilder private var stats: some View {
        stat("Cycles completed", "\(program.cyclesCompleted)")
        if let p = program.plannedWorkoutsDone {
            stat("Planned workouts done", "\(Int((Double(p.done) / Double(p.planned) * 100).rounded()))%")
        }
        if let r = program.restsAsPlanned {
            stat("Rests as planned", "\(r.taken) of \(r.planned)")
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold().monospacedDigit())
        }
        .accessibilityElement(children: .combine)
    }

    private func share(_ row: MuscleBalance) -> CGFloat {
        guard row.planned > 0 else { return row.done > 0 ? 1 : 0 }
        return min(1, CGFloat(row.done) / CGFloat(row.planned))
    }

    private func range(_ w: DateInterval) -> String {
        let f = Date.FormatStyle().weekday(.abbreviated).month(.abbreviated).day()
        return "\(w.start.formatted(f)) – \(w.end.formatted(f))"
    }
}
