import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Bring history in from Strong or Hevy, and take everything out as CSV.
struct DataTransferView: View {
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<Workout> { $0.endedAt != nil }) private var history: [Workout]

    @State private var choosing = false
    @State private var loading = false
    @State private var parsed: CSVImport.Parsed?
    @State private var fileUnit: WeightUnit = Units.current
    @State private var result: ImportResult?
    @State private var error: String?
    @State private var exportURL: URL?

    var body: some View {
        Form {
            Section {
                Button {
                    result = nil; error = nil; parsed = nil
                    choosing = true
                } label: {
                    Label("Import from Strong or Hevy", systemImage: "square.and.arrow.down")
                }
                if loading { ProgressView("Reading…") }
            } footer: {
                Text("In Strong: Settings → Export Strong Data. In Hevy: Profile → Settings → Export & Import Data → Export Workouts. Save the CSV to Files, then pick it here. Importing the same file twice won't duplicate anything.")
            }

            if let p = parsed {
                Section("\(p.source.rawValue) export") {
                    LabeledContent("Workouts", value: "\(p.workouts.count)")
                    LabeledContent("Sets", value: "\(p.setCount)")
                    LabeledContent("Exercises", value: "\(p.exerciseNames.count)")
                    if let first = p.workouts.map(\.start).min(), let last = p.workouts.map(\.start).max() {
                        LabeledContent("Dates", value: "\(first.formatted(date: .abbreviated, time: .omitted)) – \(last.formatted(date: .abbreviated, time: .omitted))")
                    }
                    if p.fileUnit == nil || p.source == .strong {
                        Picker("Weights in the file are in", selection: $fileUnit) {
                            ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0) }
                        }
                    }
                    if p.skippedRows > 0 {
                        Text("\(p.skippedRows) timed or cardio sets will be skipped. LiftLog logs weight × reps.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Button {
                        Feedback.tap()
                        let r = withAnimation(.snappy(duration: 0.22)) { Importer.apply(p, fileUnit: fileUnit, into: context) }
                        Feedback.success()
                        withAnimation(.snappy(duration: 0.22)) { result = r; parsed = nil }
                    } label: {
                        Label("Import \(p.workouts.count) workouts", systemImage: "arrow.down.circle.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.liftGreen)
                }
            }

            if let r = result {
                Section("Imported") {
                    Label("\(r.workouts) workouts, \(r.sets) sets", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.liftGreen)
                    if r.newExercises > 0 {
                        Text("\(r.newExercises) exercises weren't in your library, so they were added. Check their muscle and bar weight in Exercises.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if r.duplicates > 0 {
                        Text("\(r.duplicates) workouts were already here and were skipped.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            if let error {
                Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) }
            }

            Section {
                if let url = exportURL {
                    ShareLink(item: url) {
                        Label("Share export (\(history.count) workouts)", systemImage: "square.and.arrow.up")
                    }
                } else {
                    Button {
                        exportURL = try? Exporter.file(context)
                        Feedback.select()
                    } label: {
                        Label("Export all workouts as CSV", systemImage: "tablecells")
                    }
                    .disabled(history.isEmpty)
                }
            } footer: {
                Text("Uses Strong's CSV layout, so it opens in Strong, Hevy, Numbers or Excel. Your data is never locked in.")
            }
        }
        .navigationTitle("Import and export")
        .fileImporter(isPresented: $choosing,
                      allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data]) { res in
            guard case .success(let url) = res else { return }
            load(url)
        }
    }

    private func load(_ url: URL) {
        loading = true
        Task {
            let outcome = await Task.detached { () -> Result<CSVImport.Parsed, Error> in
                let ok = url.startAccessingSecurityScopedResource()
                defer { if ok { url.stopAccessingSecurityScopedResource() } }
                do { return .success(try CSVImport.parse(try Data(contentsOf: url))) }
                catch { return .failure(error) }
            }.value
            loading = false
            switch outcome {
            case .success(let p):
                fileUnit = p.fileUnit ?? Units.current
                withAnimation(.snappy(duration: 0.22)) { parsed = p }
                Feedback.select()
            case .failure(let e):
                error = e.localizedDescription
                Feedback.destructive()
            }
        }
    }
}

/// One exercise's history: best lifts, e1RM trend and every session.
struct ExerciseDetail: View {
    let exercise: Exercise
    @State private var editing = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 24) {
                    if exercise.tracking == .distance {
                        stat("Heaviest", exercise.best(.weight).map { Units.format($0.value) })
                        stat("Longest", exercise.best(.distance).map { Units.format($0.value) }, unit: Units.distanceSymbol)
                    } else {
                        stat("Best e1RM", exercise.best(.e1RM).map { Units.format($0.value.rounded()) })
                        stat("Heaviest", exercise.best(.weight).map { Units.format($0.value) })
                    }
                    stat("Sessions", "\(exercise.finishedSessions.count)")
                }
                .padding(.vertical, 4)
            }
            Section {
                TrendCard(exercise: exercise, highlight: nil)
                    .listRowInsets(EdgeInsets())
            }
            if !exercise.cues.isEmpty {
                Section("Your cues") { Text(exercise.cues) }
            }
            Section("History") {
                if exercise.finishedSessions.isEmpty {
                    Text("No sessions yet.").foregroundStyle(.secondary)
                }
                ForEach(exercise.finishedSessions) { we in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(we.workout?.startedAt.formatted(date: .abbreviated, time: .omitted) ?? "")
                            .font(.subheadline.weight(.semibold))
                        Text(we.completedSets.map { ($0.kind == .warmup ? "W " : "") + $0.label }.joined(separator: ", "))
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .navigationTitle(exercise.name)
        .toolbar { Button("Edit") { editing = true } }
        .sheet(isPresented: $editing) { ExerciseEditor(exercise: exercise) }
    }

    private func stat(_ title: String, _ value: String?, unit: String = Units.symbol) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value ?? "–").font(.title3.bold().monospacedDigit())
            Text(title + (title == "Sessions" ? "" : " (\(unit))")).font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension Workout {
    /// A routine with this workout's exercises, set counts and rep ranges.
    @MainActor
    func makeRoutine(in context: ModelContext) -> Routine {
        let r = Routine(name: name)
        context.insert(r)
        for (i, we) in ordered.enumerated() {
            guard let ex = we.exercise else { continue }
            let item = RoutineExercise(exercise: ex, order: i)
            let working = we.orderedSets.filter { $0.kind != .warmup && $0.isSetMarker }
            item.targetSets = max(working.count, 1)
            let reps = working.map(\.reps).filter { $0 > 0 }
            item.repLow = we.repLow ?? reps.min() ?? 8
            item.repHigh = we.repHigh ?? reps.max() ?? 10
            item.targetRPE = we.targetRPE
            item.restSeconds = we.restSeconds
            item.supersetGroup = we.supersetGroup
            item.routine = r
            context.insert(item)
        }
        context.saveOrReport()
        return r
    }
}
