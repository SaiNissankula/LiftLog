import LiftLogKit
import SwiftData
import SwiftUI

/// The exercise library: search, filter, drag into the routine (or double-click to add).
struct LibraryPane: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Exercise.name) private var exercises: [Exercise]
    let routine: Routine
    @State private var search = ""
    @State private var muscle: String?
    @State private var equipment: Equipment?
    @State private var showNew = false

    private var muscles: [String] {
        Array(Set(exercises.map(\.primaryMuscle))).sorted()
    }

    private var filtered: [Exercise] {
        exercises.filter { ex in
            (muscle == nil || ex.primaryMuscles.contains(muscle!)) &&
            (equipment == nil || ex.equipment == equipment) &&
            (search.isEmpty || ex.name.localizedCaseInsensitiveContains(search)
                || ex.primaryMuscles.contains { $0.localizedCaseInsensitiveContains(search) })
        }
    }

    /// Exercises already in this routine get a check.
    private var inRoutine: Set<PersistentIdentifier> {
        Set(routine.orderedItems.compactMap { $0.exercise?.persistentModelID })
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Exercises").font(.title2.weight(.semibold))
                    Spacer()
                    Button { showNew = true } label: { Label("New Exercise", systemImage: "plus") }
                }
                HStack(spacing: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                        TextField("Search", text: $search).textFieldStyle(.plain)
                        if !search.isEmpty {
                            Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless).foregroundStyle(.secondary)
                        }
                    }
                    .padding(6)
                    .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 8))
                    Picker("Muscle", selection: $muscle) {
                        Text("All muscles").tag(String?.none)
                        Divider()
                        ForEach(muscles, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Picker("Equipment", selection: $equipment) {
                        Text("All equipment").tag(Equipment?.none)
                        Divider()
                        ForEach(Equipment.allCases) { Text($0.label).tag(Equipment?.some($0)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }
            .padding(16)
            Divider()
            List(filtered) { ex in
                LibraryRow(exercise: ex, added: inRoutine.contains(ex.persistentModelID)) {
                    routine.insert(ex, in: context)
                    context.saveOrReport()
                }
                .draggable(ExerciseDrag.payload(for: ex)) {
                    Label(ex.name, systemImage: "dumbbell.fill")
                        .padding(8)
                        .background(.regularMaterial, in: .rect(cornerRadius: 8))
                }
            }
            .listStyle(.inset)
            .overlay {
                if filtered.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
            }
        }
        .background(.background.secondary)
        .sheet(isPresented: $showNew) {
            NewExerciseSheet { name in search = name }
        }
    }
}

private struct LibraryRow: View {
    let exercise: Exercise
    let added: Bool
    let add: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .frame(width: 22)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(exercise.name)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if added {
                Image(systemName: "checkmark").foregroundStyle(Color.liftGreen).help("Already in this routine")
            }
            Button(action: add) { Image(systemName: "plus.circle.fill") }
                .buttonStyle(.borderless)
                .opacity(hovering ? 1 : 0)
                .help("Add to the end of the routine")
        }
        .padding(.vertical, 3)
        .contentShape(.rect)
        .onHover { hovering = $0 }
        .onTapGesture(count: 2, perform: add)
    }

    private var detail: String {
        var parts = [exercise.equipmentLabel, exercise.primaryMuscles.joined(separator: ", ")]
        if exercise.tracking == .distance { parts.append("distance") }
        if exercise.unilateral { parts.append("each side") }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var icon: String {
        switch exercise.equipment {
        case .barbell: "figure.strengthtraining.traditional"
        case .dumbbell, .kettlebell: "dumbbell.fill"
        case .machine, .cable: "gearshape.2"
        case .bodyweight: "figure.core.training"
        case .other: "circle.dashed"
        }
    }
}

private struct NewExerciseSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let created: (String) -> Void
    @State private var name = ""
    @State private var equipment = Equipment.barbell
    @State private var muscle = "Chest"
    @State private var tracking = Tracking.reps
    @State private var unilateral = false
    @State private var singleBell = false

    private let muscleChoices = Muscles.all
    /// Until the muscle is picked by hand, it follows the name ("Seesaw Press" → Shoulders).
    @State private var musclePicked = false

    var body: some View {
        Form {
            TextField("Name", text: $name)
                .onChange(of: name) {
                    if !musclePicked, case let g = Muscles.guess(name), g != "Other" { muscle = g }
                }
            Picker("Equipment", selection: $equipment) {
                ForEach(Equipment.allCases) { Text($0.label).tag($0) }
            }
            Picker("Main muscle", selection: Binding(get: { muscle }, set: { muscle = $0; musclePicked = true })) {
                ForEach(muscleChoices, id: \.self) { Text($0) }
            }
            Picker("Logs", selection: $tracking) {
                ForEach(Tracking.allCases) { Text($0.label).tag($0) }
            }
            if equipment.isHandWeight {
                Toggle("One bell (not a pair)", isOn: $singleBell)
            }
            Toggle("Left and right logged separately", isOn: $unilateral)
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") {
                    let ex = Exercise(name: name.trimmingCharacters(in: .whitespaces), equipment: equipment,
                                      primary: [muscle],
                                      barWeight: equipment == .barbell ? Units.current.defaultBar : 0,
                                      isCustom: true, singleBell: equipment.isHandWeight && singleBell,
                                      tracking: tracking, unilateral: unilateral)
                    context.insert(ex)
                    context.saveOrReport()
                    created(ex.name)
                    dismiss()
                }
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}
