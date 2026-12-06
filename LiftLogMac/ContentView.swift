import LiftLogKit
import SwiftData
import SwiftUI

enum SidebarItem: Hashable {
    case routine(Routine)
    case workout(Workout)
}

struct ContentView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }, sort: \Workout.startedAt, order: .reverse)
    private var workouts: [Workout]
    @State private var selection: SidebarItem?

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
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
            }
            .onDeleteCommand {
                if case .routine(let r) = selection { delete(r) }
            }
        } detail: {
            switch selection {
            case .routine(let routine):
                RoutineBuilder(routine: routine)
                    .id(routine.persistentModelID)
            case .workout(let workout):
                WorkoutDetail(workout: workout)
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
        .onAppear {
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
        try? context.save()
        selection = .routine(r)
    }

    private func duplicate(_ routine: Routine) {
        let copy = routine.duplicate(in: context)
        try? context.save()
        selection = .routine(copy)
    }

    private func delete(_ routine: Routine) {
        if selection == .routine(routine) { selection = nil }
        context.delete(routine)
        try? context.save()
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
