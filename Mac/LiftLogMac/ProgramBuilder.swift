import LiftLogKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// The program builder: routines (and a Rest day tile) on the left to drag into the cycle in the
/// middle, and what one cycle plans per muscle on the right. Edits sync to the phone and apply
/// from the next workout.
struct ProgramBuilder: View {
    @Bindable var program: Program

    var body: some View {
        HSplitView {
            RoutineShelf(program: program)
                .frame(minWidth: 220, idealWidth: 260, maxWidth: 340)
            CyclePane(program: program)
                .frame(minWidth: 420, idealWidth: 600, maxWidth: .infinity)
            PlanPane(program: program)
                .frame(minWidth: 240, idealWidth: 300, maxWidth: 380)
        }
    }
}

/// Drag payloads for the cycle: a routine by its id, or a rest day.
enum SlotDrag {
    static let routinePrefix = "liftlog.routine:"
    static let rest = "liftlog.rest"

    static func payload(for routine: Routine) -> String {
        let data = (try? JSONEncoder().encode(routine.persistentModelID)) ?? Data()
        return routinePrefix + data.base64EncodedString()
    }

    /// The routine a payload names (nil for a rest day), or false when it's neither.
    static func decode(_ payload: String, in context: ModelContext) -> (ok: Bool, routine: Routine?) {
        if payload == rest { return (true, nil) }
        guard payload.hasPrefix(routinePrefix),
              let data = Data(base64Encoded: String(payload.dropFirst(routinePrefix.count))),
              let id = try? JSONDecoder().decode(PersistentIdentifier.self, from: data),
              let routine = context.model(for: id) as? Routine else { return (false, nil) }
        return (true, routine)
    }

    /// Inserts dropped slots in order, starting at `index` (the end when nil).
    static func insert(_ providers: [NSItemProvider], into program: Program, at index: Int?, context: ModelContext) {
        Task { @MainActor in
            var at = index
            for provider in providers {
                guard let text = try? await provider.loadText() else { continue }
                let (ok, routine) = decode(text, in: context)
                guard ok, program.insert(routine, at: at, in: context) else { continue }
                at = at.map { $0 + 1 }
            }
            context.saveOrReport()
        }
    }
}

private extension NSItemProvider {
    func loadText() async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            _ = loadTransferable(type: String.self) { result in cont.resume(with: result) }
        }
    }
}

// MARK: - Left: routines to drag in

private struct RoutineShelf: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Routine.createdAt) private var routines: [Routine]
    @Query private var programs: [Program]
    let program: Program
    @State private var filter = ""

    private var shown: [Routine] {
        routines.filter { filter.isEmpty || $0.name.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("ROUTINES · DRAG INTO THE CYCLE")
                .font(.caption.weight(.bold)).foregroundStyle(.secondary)
            TextField("Filter", text: $filter)
                .textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    tile("Rest day", "Drag in as many as you like", rest: true)
                        .draggable(SlotDrag.rest) { dragPreview("Rest day", "moon.zzz.fill") }
                        .onTapGesture(count: 2) { add(nil) }
                        .help("Drag into the cycle, or double-click to add to the end")
                    ForEach(shown) { r in
                        tile(r.name.isEmpty ? "Untitled" : r.name, detail(r), rest: false)
                            .draggable(SlotDrag.payload(for: r)) { dragPreview(r.name, "list.bullet.rectangle") }
                            .onTapGesture(count: 2) { add(r) }
                            .help("Drag into the cycle, or double-click to add to the end")
                    }
                    if routines.isEmpty {
                        Text("Make a routine first, then drag it in here.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(14)
        .background(.background.secondary)
    }

    private func add(_ routine: Routine?) {
        if program.insert(routine, at: nil, in: context) { context.saveOrReport() }
    }

    private func detail(_ r: Routine) -> String {
        let n = r.orderedItems.count
        var parts = [n == 1 ? "1 exercise" : "\(n) exercises"]
        let homes = programs.filter { p in p.routines.contains { $0 === r } }.map(\.name)
        if !homes.isEmpty { parts.append("in \(homes.joined(separator: ", "))") }
        return parts.joined(separator: " · ")
    }

    private func tile(_ title: String, _ sub: String, rest: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout.weight(.semibold))
                .foregroundStyle(rest ? Color.restBlue : .primary)
            Text(sub).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(rest ? Color.restBlue.opacity(0.08) : Color(nsColor: .controlBackgroundColor),
                    in: .rect(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(rest ? Color.restBlue.opacity(0.5) : Color.secondary.opacity(0.25),
                              style: StrokeStyle(lineWidth: 1, dash: rest ? [4, 3] : []))
        }
        .contentShape(.rect)
    }

    private func dragPreview(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .padding(8)
            .background(.regularMaterial, in: .rect(cornerRadius: 8))
    }
}

// MARK: - Middle: the cycle

private struct CyclePane: View {
    @Environment(\.modelContext) private var context
    @Bindable var program: Program
    @State private var dropTargeted = false
    @State private var exporting = false
    @State private var exportDoc: LiftLogProgramDocument?

    var body: some View {
        let cycle = program.cycle
        let state = program.state()
        VStack(alignment: .leading, spacing: 0) {
            header(cycle.count)
            Divider()
            List {
                ForEach(Array(cycle.enumerated()), id: \.element.persistentModelID) { i, slot in
                    SlotRow(number: i + 1, slot: slot, done: program.isActive && state.done.contains(i))
                        .listRowSeparator(.hidden)
                        .contextMenu {
                            Button("Remove from Cycle", role: .destructive) { remove(i) }
                        }
                }
                .onMove { from, to in
                    program.move(fromOffsets: from, toOffset: to, in: context)
                    context.saveOrReport()
                }
                .onDelete { offsets in
                    for i in offsets.sorted(by: >) { program.remove(at: i, in: context) }
                    context.saveOrReport()
                }
                .onInsert(of: [.plainText]) { index, providers in
                    SlotDrag.insert(providers, into: program, at: index, context: context)
                }
                if cycle.count < Program.maxSlots {
                    dropZone(cycle.count)
                        .listRowSeparator(.hidden)
                } else {
                    Text("The cycle is full at \(Program.maxSlots) slots. Remove one to add another.")
                        .font(.callout).foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            Text("Drop between two slots to insert. Changes reach the phone through iCloud and apply from your next workout; past workouts keep the version they ran.")
                .font(.caption).foregroundStyle(.secondary)
                .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .background(.background)
    }

    private func header(_ count: Int) -> some View {
        HStack(alignment: .firstTextBaseline) {
            TextField("Program name", text: $program.name)
                .font(.title.weight(.semibold))
                .textFieldStyle(.plain)
                .onChange(of: program.name) { context.saveOrReport() }
            Spacer()
            Text(status(count)).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            Button {
                let shared = SharedProgram(program: program)
                exportDoc = LiftLogProgramDocument(program: shared)
                exporting = true
            } label: {
                Label("Export .liftlog", systemImage: "square.and.arrow.up")
            }
            .disabled(!program.canShare)
            .help("Save a .liftlog file to share this program")
            .fileExporter(isPresented: $exporting,
                          document: exportDoc,
                          contentType: SharedProgram.contentType,
                          defaultFilename: SharedProgram(program: program).displayName) { _ in }
            Toggle("Active", isOn: Binding(
                get: { program.isActive },
                set: { on in
                    if on { program.activate(in: context) } else { program.isActive = false }
                    context.saveOrReport()
                }))
                .toggleStyle(.switch)
                .help("One program is active at a time. Turning this one on starts a fresh cycle.")
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
    }

    private func status(_ count: Int) -> String {
        var parts = [String]()
        if program.isActive { parts.append("cycle \(program.cyclesCompleted + 1)") }
        parts.append("\(count) of \(Program.maxSlots) slots")
        return parts.joined(separator: " · ")
    }

    private func remove(_ i: Int) {
        program.remove(at: i, in: context)
        context.saveOrReport()
    }

    private func dropZone(_ count: Int) -> some View {
        Text(count == 0 ? "Drop a routine or rest day here to start the cycle"
                        : "Drop a routine or rest day here to add slot \(count + 1)")
            .font(.callout)
            .frame(maxWidth: .infinity)
            .padding(14)
            .foregroundStyle(Color.liftGreen)
            .background(Color.liftGreen.opacity(dropTargeted ? 0.16 : 0.06), in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Color.liftGreen.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            }
            .onDrop(of: [.plainText], isTargeted: $dropTargeted) { providers in
                SlotDrag.insert(providers, into: program, at: nil, context: context)
                return true
            }
    }
}

private struct SlotRow: View {
    let number: Int
    let slot: ProgramSlot
    let done: Bool

    var body: some View {
        HStack(spacing: 12) {
            Text("\(number)")
                .font(.caption.weight(.bold)).monospacedDigit()
                .frame(width: 24, height: 24)
                .background(.quaternary, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text(slot.title).font(.body.weight(.semibold))
                    .foregroundStyle(slot.isRest ? Color.restBlue : .primary)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if done {
                Text("Done").font(.caption.weight(.semibold)).foregroundStyle(Color.liftGreen)
            }
            Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).help("Drag to reorder")
        }
        .padding(.vertical, 8).padding(.horizontal, 12)
        .background(slot.isRest ? Color.restBlue.opacity(0.06) : Color.secondary.opacity(0.08),
                    in: .rect(cornerRadius: 10))
        .padding(.vertical, 3)
    }

    private var detail: String {
        if slot.isRest { return "Fills in after a day off; training steps over it" }
        return slot.routine?.orderedItems.compactMap { $0.exercise?.name }.joined(separator: " · ") ?? ""
    }
}

// MARK: - Right: the plan

private struct PlanPane: View {
    let program: Program

    var body: some View {
        let plan = program.plannedSets
        let most = plan.map(\.sets).max() ?? 1
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("PLANNED SETS PER CYCLE")
                    .font(.caption.weight(.bold)).foregroundStyle(.secondary)
                if plan.isEmpty {
                    Text("Add routines to see the sets each muscle gets in one cycle.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                ForEach(plan, id: \.muscle) { row in
                    HStack(spacing: 8) {
                        Text(row.muscle).frame(width: 90, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(.quaternary)
                                Capsule().fill(Color.liftGreen)
                                    .frame(width: g.size.width * CGFloat(row.sets) / CGFloat(most))
                            }
                        }
                        .frame(height: 8)
                        Text("\(row.sets)").monospacedDigit().frame(width: 26, alignment: .trailing)
                    }
                    .font(.callout)
                }
                Text("Per cycle. On the phone, this sits next to the sets you did in the last 7 days.")
                    .font(.caption).foregroundStyle(.secondary)
                if program.isActive {
                    Divider().padding(.vertical, 4)
                    Text("ADHERENCE").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    LabeledContent("Cycles completed", value: "\(program.cyclesCompleted)")
                    if let p = program.plannedWorkoutsDone {
                        LabeledContent("Planned workouts done", value: "\(p.done) of \(p.planned)")
                    }
                    if let r = program.restsAsPlanned {
                        LabeledContent("Rests as planned", value: "\(r.taken) of \(r.planned)")
                    }
                }
            }
            .padding(16)
        }
        .background(.background.secondary)
    }
}

extension Color {
    /// Rest days: the same calm blue as on the phone, lighter in dark mode.
    static let restBlue = Color(NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 0.62, green: 0.76, blue: 1, alpha: 1)
            : NSColor(red: 0.17, green: 0.34, blue: 0.59, alpha: 1)
    })
}
