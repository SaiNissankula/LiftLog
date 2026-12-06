import LiftLogKit
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LiftLogProgramDocument: FileDocument {
    static var readableContentTypes: [UTType] { [SharedProgram.contentType, .json] }
    static var writableContentTypes: [UTType] { [SharedProgram.contentType] }

    var program: SharedProgram

    init(program: SharedProgram) {
        self.program = program
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw SharedProgram.ShareError.unreadable
        }
        self.program = try SharedProgram.decode(fileData: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try program.fileData())
    }
}

/// Inline "Add this program?" confirmation in the Mac sidebar (no popups).
struct MacPendingProgramCard: View {
    @Environment(\.modelContext) private var context
    let shared: SharedProgram
    let onAccepted: (Program) -> Void
    let onDismiss: () -> Void

    var body: some View {
        let duplicate = shared.matchesExistingProgram(in: context)
        let missing = shared.newExerciseNames(in: context)
        VStack(alignment: .leading, spacing: 8) {
            Text(duplicate ? "ALREADY IN YOUR PROGRAMS" : "ADD THIS PROGRAM?")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(duplicate ? .orange : Color.liftGreen)
            Text(shared.displayName)
                .font(.headline)
            Text(shared.summaryLine)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !missing.isEmpty {
                Text("Adds \(missing.count == 1 ? "1 custom exercise" : "\(missing.count) custom exercises") (\(missing.prefix(2).joined(separator: ", "))\(missing.count > 2 ? "…" : "")).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Text("Imported inactive so your active cycle stays as is.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 6) {
                Button(duplicate ? "Add a Copy" : "Add") {
                    if let res = try? shared.importInto(context, asCopy: duplicate) {
                        onAccepted(res.program)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.liftGreen)
                .controlSize(.small)

                Button("Not Now") {
                    onDismiss()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(8)
        .background(Color.liftGreen.opacity(0.10), in: .rect(cornerRadius: 10))
    }
}

/// Read-only detail pane on Mac while reviewing an incoming `.liftlog` file.
struct MacSharedProgramPreview: View {
    let program: SharedProgram

    var body: some View {
        let slots = program.slotSummaries
        let muscles = program.plannedSets
        let top = muscles.map(\.sets).max() ?? 1
        HSplitView {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("SHARED PROGRAM PREVIEW · INACTIVE COPY")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.liftGreen)
                    Text(program.displayName)
                        .font(.title.weight(.semibold))
                    Text(program.summaryLine)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Divider().padding(.vertical, 4)
                    ForEach(slots, id: \.index) { slot in
                        HStack(spacing: 12) {
                            Text("\(slot.index + 1)")
                                .font(.caption.weight(.bold)).monospacedDigit()
                                .frame(width: 24, height: 24)
                                .background(.quaternary, in: .circle)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(slot.title)
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(slot.isRest ? Color.restBlue : .primary)
                                if !slot.isRest && !slot.exerciseList.isEmpty {
                                    Text(slot.exerciseList)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            Spacer()
                            Text(slot.isRest ? "Rest" : (slot.exerciseCount == 1 ? "1 exercise" : "\(slot.exerciseCount) exercises"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8).padding(.horizontal, 12)
                        .background(slot.isRest ? Color.restBlue.opacity(0.06) : Color.secondary.opacity(0.08),
                                    in: .rect(cornerRadius: 10))
                    }
                }
                .padding(20)
            }
            .frame(minWidth: 420, maxWidth: .infinity)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("PLANNED SETS PER CYCLE")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                    ForEach(muscles, id: \.muscle) { row in
                        HStack(spacing: 8) {
                            Text(row.muscle).frame(width: 90, alignment: .leading)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(.quaternary)
                                    Capsule().fill(Color.liftGreen)
                                        .frame(width: g.size.width * CGFloat(row.sets) / CGFloat(top))
                                }
                            }
                            .frame(height: 8)
                            Text("\(row.sets)").monospacedDigit().frame(width: 26, alignment: .trailing)
                        }
                        .font(.callout)
                    }
                }
                .padding(16)
            }
            .frame(minWidth: 240, idealWidth: 300, maxWidth: 360)
            .background(.background.secondary)
        }
    }
}
