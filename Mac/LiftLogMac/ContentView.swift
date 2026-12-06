import LiftLogKit
import SwiftData
import SwiftUI

enum SidebarItem: Hashable {
    case routine(Routine)
    case workout(Workout)
    case program(Program)
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @Query(sort: \Program.createdAt) private var programs: [Program]
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var workouts: [Workout]
    @State private var selection: SidebarItem?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Programs") {
                    ForEach(programs) { program in
                        ProgramSidebarRow(program: program)
                            .tag(SidebarItem.program(program))
                            .contextMenu {
                                Button("Delete", role: .destructive) { delete(program) }
                            }
                    }
                    if programs.isEmpty {
                        Text("A program repeats a cycle of routines and rest days.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                Section("Routines") {
                    ForEach(routines) { routine in
                        RoutineSidebarRow(routine: routine)
                            .tag(SidebarItem.routine(routine))
                            .contextMenu {
                                Button("Duplicate") { duplicate(routine) }
                                Divider()
                                Button("Delete", role: .destructive) { delete(routine) }
                            }
                    }
                    if routines.isEmpty {
                        Text("No routines yet").foregroundStyle(.secondary)
                    }
                }
                Section("History") {
                    ForEach(workouts.prefix(100)) { workout in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(workout.name)
                            Text(workout.startedAt, format: .dateTime.weekday(.abbreviated).month().day())
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(SidebarItem.workout(workout))
                    }
                    if workouts.isEmpty {
                        Text("Workouts you log on the iPhone show up here.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 230)
            .toolbar {
                ToolbarItem {
                    Button { newRoutine() } label: { Label("New Routine", systemImage: "plus") }
                        .help("New routine (⌘N)")
                }
                ToolbarItem {
                    Button { newProgram() } label: { Label("New Program", systemImage: "repeat") }
                        .help("New program (⇧⌘N)")
                }
            }
            .onDeleteCommand {
                switch selection {
                case .routine(let r): delete(r)
                case .program(let p): delete(p)
                default: break
                }
            }
        } detail: {
            switch selection {
            case .routine(let routine):
                RoutineBuilder(routine: routine)
                    .id(routine.persistentModelID)
            case .workout(let workout):
                WorkoutDetail(workout: workout)
            case .program(let program):
                ProgramBuilder(program: program)
                    .id(program.persistentModelID)
            case nil:
                ContentUnavailableView {
                    Label("Build a routine", systemImage: "list.bullet.rectangle")
                } description: {
                    Text("Create a routine, then drag exercises from the library into it. It syncs to LiftLog on your iPhone.")
                } actions: {
                    Button("New Routine") { newRoutine() }.buttonStyle(.borderedProminent)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .newRoutine)) { _ in newRoutine() }
        .onReceive(NotificationCenter.default.publisher(for: .newProgram)) { _ in newProgram() }
        .onAppear {
            #if DEBUG
            if CommandLine.arguments.contains("-showProgram"), let p = programs.first {
                selection = .program(p)
                return
            }
            #endif
            if selection == nil, let first = routines.first { selection = .routine(first) }
        }
    }

    private func newRoutine() {
        let taken = Set(routines.map(\.name))
        var name = "New Routine"
        var n = 2
        while taken.contains(name) { name = "New Routine \(n)"; n += 1 }
        let r = Routine(name: name)
        context.insert(r)
        context.saveOrReport()
        selection = .routine(r)
    }

    private func newProgram() {
        let taken = Set(programs.map(\.name))
        var name = "New Program"
        var n = 2
        while taken.contains(name) { name = "New Program \(n)"; n += 1 }
        let p = Program.make(named: name, in: context)
        if !programs.contains(where: \.isActive) { p.activate(in: context) }
        context.saveOrReport()
        selection = .program(p)
    }

    private func delete(_ program: Program) {
        if selection == .program(program) { selection = nil }
        context.delete(program)
        context.saveOrReport()
    }

    private func duplicate(_ routine: Routine) {
        let copy = routine.duplicate(in: context)
        context.saveOrReport()
        selection = .routine(copy)
    }

    private func delete(_ routine: Routine) {
        if selection == .routine(routine) { selection = nil }
        context.delete(routine)
        context.saveOrReport()
    }
}

private struct RoutineSidebarRow: View {
    let routine: Routine

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(routine.name.isEmpty ? "Untitled" : routine.name)
            Text(summary).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        let n = routine.orderedItems.count
        return n == 1 ? "1 exercise" : "\(n) exercises"
    }
}

private struct ProgramSidebarRow: View {
    let program: Program

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(program.name.isEmpty ? "Untitled" : program.name)
            Text(summary).font(.caption).foregroundStyle(program.isActive ? Color.liftGreen : .secondary)
        }
    }

    private var summary: String {
        let cycle = program.cycle
        let rests = cycle.filter(\.isRest).count
        var parts = [program.isActive ? "Active" : "Inactive", "\(cycle.count - rests) workouts"]
        if rests > 0 { parts.append(rests == 1 ? "1 rest day" : "\(rests) rest days") }
        return parts.joined(separator: " · ")
    }
}
