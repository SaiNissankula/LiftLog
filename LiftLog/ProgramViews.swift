import SwiftData
import SwiftUI

// MARK: - Home card

/// The active program on the Start tab: what's next, how far through the cycle you are, a soft
/// overlap hint, the rest of the cycle, and the long-break question.
struct ProgramCard: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    @Query(filter: #Predicate<Program> { $0.isActive }, sort: \Program.createdAt, order: .reverse)
    private var active: [Program]
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var history: [Workout]

    var body: some View {
        if let program = active.first, !program.cycle.isEmpty {
            let recent = Array(history.prefix(20))
            let progress = program.progress
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(program.name.isEmpty ? "Program" : program.name)
                            .font(.caption.weight(.heavy)).foregroundStyle(Color.liftGreen)
                        Spacer()
                        Text("\(progress.done) of \(progress.total) done this cycle")
                            .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    }
                    ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                        .tint(.liftGreen)
                    if let days = program.longBreak() {
                        longBreak(program, days: days)
                    }
                    if program.nextUp?.isRest == true {
                        Label("Rest day planned. It ticks off by itself; training today just steps over it.",
                              systemImage: "bed.double")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let slot = program.nextWorkout, let routine = slot.routine {
                        Button {
                            session.start(routine: routine, slot: slot)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Next up").font(.caption).foregroundStyle(.secondary)
                                    Text(routine.name).font(.title3.bold()).foregroundStyle(.primary)
                                    hint(routine, recent)
                                }
                                Spacer()
                                Image(systemName: "play.circle.fill").font(.title)
                                    .foregroundStyle(Color.liftGreen)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .disabled(routine.orderedItems.isEmpty)
                    }
                }
                .padding(.vertical, 4)
                .onAppear {
                    program.rollOver()
                    try? context.save()
                }
                let others = Array(program.remaining.filter { !$0.isRest }.dropFirst())
                if !others.isEmpty {
                    ForEach(others) { slot in
                        if let routine = slot.routine {
                            Button {
                                session.start(routine: routine, slot: slot)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(routine.name).foregroundStyle(.primary)
                                        hint(routine, recent)
                                    }
                                    Spacer()
                                    Image(systemName: "play.fill").foregroundStyle(.secondary)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .disabled(routine.orderedItems.isEmpty)
                        }
                    }
                }
            } footer: {
                if !(program.remaining.dropFirst().isEmpty) {
                    Text("Do them in any order. The cycle starts again once all \(progress.total) are done.")
                }
            }
        }
    }

    @ViewBuilder
    private func hint(_ routine: Routine, _ recent: [Workout]) -> some View {
        if let text = routine.overlapHint(recent: recent) {
            Label(text, systemImage: "info.circle")
                .font(.caption).foregroundStyle(.orange)
        }
    }

    private func longBreak(_ program: Program, days: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("It's been \(days) days. Pick up where you left off, or start the cycle again?")
                .font(.subheadline)
            HStack {
                Button("Resume") {
                    program.resumeAfterBreak()
                    try? context.save()
                }
                .buttonStyle(.bordered)
                Button("Restart cycle") {
                    program.restartCycle()
                    try? context.save()
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(10)
        .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 10))
    }
}

// MARK: - Summary choice

/// Ending a program workout early: one tap to count it or keep it pending.
struct ProgramEndEarly: View {
    @Environment(WorkoutSession.self) private var session
    let workout: Workout

    var body: some View {
        if let program = workout.programVersion?.program, workout.loggedShare < 1 {
            let counts = session.countsForProgram
            VStack(alignment: .leading, spacing: 8) {
                Text("\(Int((workout.loggedShare * 100).rounded()))% of sets logged")
                    .font(.headline)
                Picker("Program", selection: Binding(get: { session.countsForProgram },
                                                     set: { session.programChoice = $0 })) {
                    Text("Count it").tag(true)
                    Text("Keep pending").tag(false)
                }
                .pickerStyle(.segmented)
                Text(counts ? "Ticks off \(workout.name) in \(program.name)."
                            : "\(workout.name) stays on the list in \(program.name).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Editor

struct ProgramRow: View {
    let program: Program

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(program.name.isEmpty ? "Untitled program" : program.name).font(.headline)
                if program.isActive {
                    Text("ACTIVE").font(.caption2.weight(.heavy))
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color.liftGreen.opacity(0.25), in: .capsule)
                }
            }
            Text(program.isActive
                 ? "\(program.progress.done) of \(program.cycle.count) done this cycle"
                 : "\(program.cycle.count) workouts per cycle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

struct ProgramEditor: View {
    @Environment(\.modelContext) private var context
    @Bindable var program: Program
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @State private var confirmRestart = false

    var body: some View {
        let cycle = program.cycle
        let done = program.isActive ? program.donePositions : []
        Form {
            Section {
                TextField("Name", text: $program.name).font(.headline)
                Toggle("Active program", isOn: Binding(get: { program.isActive }, set: { on in
                    if on { program.activate(in: context) } else { program.isActive = false }
                    try? context.save()
                }))
            } footer: {
                Text("One program is active at a time. Turning one on starts a fresh cycle.")
            }
            Section {
                ForEach(Array(cycle.enumerated()), id: \.element.persistentModelID) { i, slot in
                    HStack {
                        Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 24)
                        Text(slot.title).foregroundStyle(slot.isRest ? .secondary : .primary)
                        Spacer()
                        if done.contains(i) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.liftGreen)
                        }
                    }
                }
                .onMove { from, to in
                    program.move(fromOffsets: from, toOffset: to, in: context)
                    try? context.save()
                }
                .onDelete { idx in
                    for i in idx.sorted(by: >) { program.remove(at: i, in: context) }
                    try? context.save()
                }
                Menu {
                    Button("Rest day") {
                        program.addRest(in: context)
                        try? context.save()
                    }
                    ForEach(routines) { r in
                        Button(r.name.isEmpty ? "Untitled" : r.name) {
                            program.add(r, in: context)
                            try? context.save()
                        }
                    }
                } label: {
                    Label("Add workout", systemImage: "plus")
                }
                .disabled(cycle.count >= Program.maxSlots)
            } header: {
                Text("Cycle · \(cycle.count) of \(Program.maxSlots) slots")
            } footer: {
                Text("A routine can appear more than once. A rest day fills in by itself after a day with no workout, and is stepped over if you train instead. Edits apply from your next workout; past workouts keep the version they ran.")
            }
            if program.isActive {
                Section {
                    LabeledContent("Cycles completed", value: "\(program.cyclesCompleted)")
                    Button("Restart this cycle", role: .destructive) { confirmRestart = true }
                        .disabled(done.isEmpty)
                }
            }
        }
        .navigationTitle(program.name.isEmpty ? "Program" : program.name)
        .toolbar { EditButton() }
        .confirmationDialog("Restart the cycle?", isPresented: $confirmRestart, titleVisibility: .visible) {
            Button("Restart cycle", role: .destructive) {
                program.restartCycle()
                try? context.save()
            }
        } message: {
            Text("Every workout in the cycle goes back to not done. Your logged workouts stay in History.")
        }
    }
}
