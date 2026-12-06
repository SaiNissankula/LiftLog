import LiftLogKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The routine being built on the left, the exercise library on the right.
struct RoutineBuilder: View {
    @Bindable var routine: Routine

    var body: some View {
        HSplitView {
            RoutinePane(routine: routine)
                .frame(minWidth: 480, idealWidth: 640, maxWidth: .infinity)
            LibraryPane(routine: routine)
                .frame(minWidth: 340, idealWidth: 520, maxWidth: .infinity)
        }
    }
}

/// What a library row carries while it's dragged: the exercise's store identifier as text.
enum ExerciseDrag {
    static let prefix = "liftlog.exercise:"

    static func payload(for exercise: Exercise) -> String {
        let data = (try? JSONEncoder().encode(exercise.persistentModelID)) ?? Data()
        return prefix + data.base64EncodedString()
    }

    static func exercise(from payload: String, in context: ModelContext) -> Exercise? {
        guard payload.hasPrefix(prefix),
              let data = Data(base64Encoded: String(payload.dropFirst(prefix.count))),
              let id = try? JSONDecoder().decode(PersistentIdentifier.self, from: data) else { return nil }
        return context.model(for: id) as? Exercise
    }

    /// Reads dropped payloads and inserts the exercises in order, starting at `index`.
    static func insert(_ providers: [NSItemProvider], into routine: Routine, at index: Int?, context: ModelContext) {
        Task { @MainActor in
            var at = index
            for provider in providers {
                guard let text = try? await provider.loadString(),
                      let exercise = exercise(from: text, in: context) else { continue }
                routine.insert(exercise, at: at, in: context)
                at = at.map { $0 + 1 }
            }
            try? context.save()
        }
    }
}

private extension NSItemProvider {
    func loadString() async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            _ = loadTransferable(type: String.self) { result in cont.resume(with: result) }
        }
    }
}

// MARK: - Left: the routine

private struct RoutinePane: View {
    @Environment(\.modelContext) private var context
    @Bindable var routine: Routine
    @State private var dropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            if routine.orderedItems.isEmpty {
                emptyDropZone
            } else {
                List {
                    ForEach(routine.orderedItems) { item in
                        RoutineItemRow(item: item, routine: routine)
                            .listRowSeparator(.hidden)
                    }
                    .onMove { from, to in
                        routine.move(fromOffsets: from, toOffset: to)
                        try? context.save()
                    }
                    .onInsert(of: [.plainText]) { index, providers in
                        ExerciseDrag.insert(providers, into: routine, at: index, context: context)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .background(.background)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Routine name", text: $routine.name)
                .font(.title.weight(.semibold))
                .textFieldStyle(.plain)
            TextField("Notes", text: $routine.notes, axis: .vertical)
                .textFieldStyle(.plain)
                .foregroundStyle(.secondary)
                .lineLimit(1...3)
            Text(summary)
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .onChange(of: routine.name) { try? context.save() }
        .onChange(of: routine.notes) { try? context.save() }
    }

    private var summary: String {
        let items = routine.orderedItems
        guard !items.isEmpty else { return "Drag exercises in from the library." }
        let sets = items.reduce(0) { $0 + $1.targetSets }
        let supersets = routine.blocks.filter { $0.count > 1 }.count
        var parts = ["\(items.count) exercise\(items.count == 1 ? "" : "s")", "\(sets) sets",
                     "about \(RoutineMath.minutes(routine)) min"]
        if supersets > 0 { parts.append("\(supersets) superset\(supersets == 1 ? "" : "s")") }
        return parts.joined(separator: " · ")
    }

    private var emptyDropZone: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.left.to.line")
                .font(.system(size: 34, weight: .light))
                .rotationEffect(.degrees(180))
            Text("Drag exercises here")
                .font(.title3.weight(.medium))
            Text("Or double-click one in the library.")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(dropTargeted ? Color.liftGreen : .secondary)
        .background {
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                .foregroundStyle(dropTargeted ? Color.liftGreen : Color.secondary.opacity(0.4))
                .padding(20)
        }
        .onDrop(of: [.plainText], isTargeted: $dropTargeted) { providers in
            ExerciseDrag.insert(providers, into: routine, at: nil, context: context)
            return true
        }
    }
}

enum RoutineMath {
    /// A rough session length: ~45 s per set plus the rest after it. Supersets rest once per round.
    static func minutes(_ routine: Routine) -> Int {
        var seconds = 0
        for block in routine.blocks {
            let rounds = block.map(\.targetSets).max() ?? 0
            let work = block.reduce(0) { $0 + $1.targetSets * 45 }
            let rest = (block.last?.restSeconds ?? 0) * max(rounds - 1, 0)
            seconds += work + rest + 60 // setup / walking between stations
        }
        return max(1, Int((Double(seconds) / 60).rounded()))
    }
}

private struct RoutineItemRow: View {
    @Environment(\.modelContext) private var context
    @Bindable var item: RoutineExercise
    let routine: Routine

    private var position: (first: Bool, last: Bool)? {
        guard let g = item.supersetGroup else { return nil }
        let list = routine.orderedItems
        guard let i = list.firstIndex(where: { $0 === item }) else { return nil }
        let prev = i > 0 && list[i - 1].supersetGroup == g
        let next = i + 1 < list.count && list[i + 1].supersetGroup == g
        return (!prev, !next)
    }

    private var isLast: Bool { routine.orderedItems.last === item }
    private var isDistance: Bool { item.exercise?.tracking == .distance }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            supersetRail
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .padding(.top, 4)
                .help("Drag to reorder")
            VStack(alignment: .leading, spacing: 10) {
                titleRow
                controls
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
        .padding(.vertical, position.map { $0.last ? 4 : 0 } ?? 4)
        .padding(.top, position.map { $0.first ? 0 : -2 } ?? 0)
        .onChange(of: item.targetSets) { try? context.save() }
        .onChange(of: item.repLow) { try? context.save() }
        .onChange(of: item.repHigh) { try? context.save() }
        .onChange(of: item.restSeconds) { try? context.save() }
        .onChange(of: item.targetRPE) { try? context.save() }
    }

    private var supersetRail: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(item.supersetGroup == nil ? Color.clear : .orange)
            .frame(width: 4)
            .padding(.vertical, -10)
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.exercise?.name ?? "Exercise").font(.headline)
                    if position?.first == true {
                        Text("SUPERSET")
                            .font(.caption2.weight(.heavy))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color.orange.opacity(0.2), in: .capsule)
                            .foregroundStyle(.orange)
                    }
                }
                if let ex = item.exercise {
                    Text("\(ex.equipmentLabel) · \(ex.primaryMuscle)\(ex.unilateral ? " · each side" : "")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button {
                routine.toggleSuperset(item)
                try? context.save()
            } label: {
                Image(systemName: "link")
                    .foregroundStyle(item.supersetGroup == nil ? Color.secondary : .orange)
            }
            .buttonStyle(.borderless)
            .disabled(item.supersetGroup == nil && isLast)
            .help(item.supersetGroup == nil ? "Superset with the next exercise" : "Take this superset apart")
            Button(role: .destructive) {
                routine.remove(item, in: context)
                try? context.save()
            } label: {
                Image(systemName: "xmark.circle.fill")
            }
            .buttonStyle(.borderless)
            .tint(.secondary)
            .foregroundStyle(.secondary)
            .help("Remove from routine")
        }
    }

    /// One line when the pane is wide enough, two when it isn't.
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { volumeControls; timingControls }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 16) { volumeControls }
                HStack(spacing: 16) { timingControls }
            }
        }
        .font(.callout)
    }

    @ViewBuilder private var volumeControls: some View {
        NumberStepper(label: "Sets", value: $item.targetSets, range: 1...10)
        if isDistance {
            Text("Logs distance").foregroundStyle(.secondary).fixedSize()
        } else {
            HStack(spacing: 6) {
                Text("Reps").foregroundStyle(.secondary).fixedSize()
                TextField("Low", value: repLow, format: .number)
                    .labelsHidden().textFieldStyle(.roundedBorder)
                    .frame(width: 40).multilineTextAlignment(.center)
                Text("to").foregroundStyle(.secondary).fixedSize()
                TextField("High", value: repHigh, format: .number)
                    .labelsHidden().textFieldStyle(.roundedBorder)
                    .frame(width: 40).multilineTextAlignment(.center)
            }
            .fixedSize()
        }
    }

    @ViewBuilder private var timingControls: some View {
        Picker("Rest", selection: $item.restSeconds) {
            ForEach(restChoices, id: \.self) { Text(TimeInterval($0).clock).tag($0) }
        }
        .fixedSize()
        Picker("RPE", selection: $item.targetRPE) {
            Text("—").tag(Double?.none)
            ForEach(RPE.values, id: \.self) { Text(RPE.format($0)).tag(Double?.some($0)) }
        }
        .fixedSize()
    }

    private var restChoices: [Int] {
        let base = [0, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300]
        return base.contains(item.restSeconds) ? base : (base + [item.restSeconds]).sorted()
    }

    /// Low can't pass high and both stay 1…50.
    private var repLow: Binding<Int> {
        Binding(get: { item.repLow }, set: {
            item.repLow = min(max($0, 1), 50)
            if item.repHigh < item.repLow { item.repHigh = item.repLow }
        })
    }
    private var repHigh: Binding<Int> {
        Binding(get: { item.repHigh }, set: {
            item.repHigh = min(max($0, 1), 50)
            if item.repLow > item.repHigh { item.repLow = item.repHigh }
        })
    }
}

private struct NumberStepper: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>

    var body: some View {
        HStack(spacing: 6) {
            Text(label).foregroundStyle(.secondary)
            Text("\(value)").monospacedDigit().frame(minWidth: 18)
            Stepper(label, value: $value, in: range).labelsHidden()
        }
        .fixedSize()
    }
}
