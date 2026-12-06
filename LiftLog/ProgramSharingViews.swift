import MessageUI
import Messages
import Observation
import SwiftData
import SwiftUI
import UIKit

enum HomeTab: Hashable {
    case start, routines, history, settings
}

/// Holds an incoming shared program until the user taps Add or Not now (#60).
/// Never shows a modal or alert; routes to Routines when idle, or waits quietly if mid-workout.
@Observable
final class ProgramInbox {
    var selectedTab: HomeTab = .start
    var pending: SharedProgram?
    var errorMessage: String?
    var midWorkoutNotice: String?
    private var noticeGeneration = 0

    func handle(url: URL, workoutActive: Bool) {
        if url.scheme == SharedProgram.urlScheme, url.host == "routines" {
            if !workoutActive { selectedTab = .routines }
            return
        }
        do {
            let decoded = try SharedProgram.decode(from: url)
            // Clear any duplicate staged snapshot in the App Group.
            _ = ProgramSnapshotStore.consumePendingImport()
            receive(decoded, workoutActive: workoutActive)
        } catch {
            errorMessage = error.localizedDescription
            pending = nil
            if !workoutActive {
                selectedTab = .routines
                Feedback.destructive()
            }
        }
    }

    func checkAppGroup(workoutActive: Bool) {
        if let staged = ProgramSnapshotStore.consumePendingImport() {
            receive(staged, workoutActive: workoutActive)
        }
    }

    func receive(_ program: SharedProgram, workoutActive: Bool) {
        errorMessage = nil
        withAnimation(.snappy(duration: 0.22)) {
            pending = program
            selectedTab = .routines
        }
        if workoutActive {
            showMidWorkoutNotice("“\(program.displayName)” saved to Routines for after your workout")
        } else {
            Feedback.select()
        }
    }

    func dismiss() {
        Feedback.tap()
        withAnimation(.snappy(duration: 0.22)) {
            pending = nil
            errorMessage = nil
        }
    }

    func dismissMidWorkoutNotice() {
        withAnimation(.snappy(duration: 0.2)) { midWorkoutNotice = nil }
    }

    private func showMidWorkoutNotice(_ text: String) {
        noticeGeneration += 1
        let gen = noticeGeneration
        withAnimation(.snappy(duration: 0.22)) { midWorkoutNotice = text }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            if self.noticeGeneration == gen {
                withAnimation(.snappy(duration: 0.22)) { self.midWorkoutNotice = nil }
            }
        }
    }
}

// MARK: - Sender controls (in-app iMessage composer + .liftlog share sheet)

struct ProgramSharePayload: Identifiable {
    let id = UUID()
    let message: MSMessage
}

struct ProgramFilePayload: Identifiable {
    let id = UUID()
    let url: URL
}

/// Toolbar or context-menu share control for a program. Uses `MFMessageComposeViewController`
/// for the custom iMessage bubble when available, and `.liftlog` file sharing everywhere.
struct ProgramShareButton: View {
    @Environment(\.modelContext) private var context
    let program: Program
    var labelTitle = "Share"

    @State private var messagePayload: ProgramSharePayload?
    @State private var filePayload: ProgramFilePayload?

    var body: some View {
        Group {
            if MFMessageComposeViewController.canSendText() {
                Menu {
                    Button {
                        sendViaIMessage()
                    } label: {
                        Label("Send via iMessage", systemImage: "message.fill")
                    }
                    Button {
                        shareFile()
                    } label: {
                        Label("Share .liftlog File…", systemImage: "doc.badge.arrow.up")
                    }
                } label: {
                    Label(labelTitle, systemImage: "square.and.arrow.up")
                }
            } else {
                Button {
                    shareFile()
                } label: {
                    Label(labelTitle, systemImage: "square.and.arrow.up")
                }
            }
        }
        .disabled(!program.canShare)
        .sheet(item: $messagePayload) { item in
            MessageComposeSheet(message: item.message)
                .ignoresSafeArea()
        }
        .sheet(item: $filePayload) { item in
            ActivityShareSheet(items: [item.url])
                .presentationDetents([.medium, .large])
        }
    }

    private func sendViaIMessage() {
        ProgramSnapshotStore.sync(from: context)
        let shared = SharedProgram(program: program)
        guard let msg = try? ProgramMessage.make(for: shared) else { return }
        Feedback.select()
        messagePayload = ProgramSharePayload(message: msg)
    }

    private func shareFile() {
        ProgramSnapshotStore.sync(from: context)
        let shared = SharedProgram(program: program)
        guard let url = try? shared.writeTemporaryFile() else { return }
        Feedback.select()
        filePayload = ProgramFilePayload(url: url)
    }
}

private struct MessageComposeSheet: UIViewControllerRepresentable {
    @Environment(\.dismiss) private var dismiss
    let message: MSMessage

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let vc = MFMessageComposeViewController()
        vc.messageComposeDelegate = context.coordinator
        vc.message = message
        return vc
    }

    func updateUIViewController(_ uiViewController: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }

        nonisolated func messageComposeViewController(_ controller: MFMessageComposeViewController,
                                                      didFinishWith result: MessageComposeResult) {
            Task { @MainActor in dismiss() }
        }
    }
}

private struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Recipient inline confirmation ("Add this program?", no popups)

struct PendingProgramImportSection: View {
    @Environment(\.modelContext) private var context
    @Environment(ProgramInbox.self) private var inbox
    let onImported: (Program) -> Void

    var body: some View {
        if let shared = inbox.pending {
            let duplicate = shared.matchesExistingProgram(in: context)
            let missing = shared.newExerciseNames(in: context)
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(duplicate ? "ALREADY IN YOUR PROGRAMS" : "ADD THIS PROGRAM?")
                            .font(.caption.weight(.heavy))
                            .foregroundStyle(duplicate ? Color.hintOrange : Color.liftGreenText)
                        Spacer()
                        Text(shared.summaryLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Text(shared.displayName)
                        .font(.title3.bold())

                    slotFlowText(shared.slotSummaries)
                        .font(.footnote)
                        .lineLimit(3)

                    Text(footnote(missing: missing))
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Button(duplicate ? "Add a copy" : "Add program") {
                            accept(shared, asCopy: duplicate)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.liftGreen)
                        .foregroundStyle(.black)
                        .fontWeight(.semibold)

                        Button("Not now") {
                            inbox.dismiss()
                        }
                        .buttonStyle(.bordered)
                    }
                    .controlSize(.regular)
                }
                .padding(.vertical, 6)
            }
        } else if let err = inbox.errorMessage {
            Section {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.subheadline)
                    Spacer()
                    Button("Dismiss") { inbox.dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.borderless)
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func slotFlowText(_ slots: [SharedProgram.SlotSummary]) -> Text {
        let separator = Text(" · ").foregroundStyle(.secondary)
        return slots.enumerated().reduce(Text("")) { combined, entry in
            let (index, slot) = entry
            let part = Text("\(index + 1). \(slot.title)")
                .foregroundStyle(slot.isRest ? Color.restBlue : Color.primary)
            return index == 0 ? part : Text("\(combined)\(separator)\(part)")
        }
    }

    private func footnote(missing: [String]) -> String {
        let base = "Comes in inactive so your current cycle stays untouched."
        guard !missing.isEmpty else { return base }
        let names = missing.prefix(3).joined(separator: ", ")
            + (missing.count > 3 ? " +\(missing.count - 3) more" : "")
        let noun = missing.count == 1 ? "1 new exercise" : "\(missing.count) new exercises"
        return "\(base) \(noun) (\(names)) will be added to your library."
    }

    private func accept(_ shared: SharedProgram, asCopy: Bool) {
        guard let imported = try? shared.importInto(context, asCopy: asCopy) else {
            inbox.errorMessage = SharedProgram.ShareError.unreadable.errorDescription
            inbox.pending = nil
            return
        }
        ProgramSnapshotStore.sync(from: context)
        Feedback.success()
        withAnimation(.snappy(duration: 0.22)) {
            inbox.pending = nil
            inbox.errorMessage = nil
            onImported(imported.program)
        }
    }
}

/// Right-pane read-only preview on unfolded Duo while reviewing an incoming shared program.
struct SharedProgramPreviewView: View {
    let program: SharedProgram

    var body: some View {
        let slots = program.slotSummaries
        let muscles = program.plannedSets
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SHARED PROGRAM PREVIEW")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Color.liftGreenText)
                    Text(program.displayName)
                        .font(.title2.bold())
                    Text(program.summaryLine)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section("Cycle · \(slots.count) slots") {
                ForEach(slots, id: \.index) { s in
                    HStack(alignment: .top, spacing: 10) {
                        Text("\(s.index + 1)")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 22, alignment: .leading)
                        if s.isRest {
                            Label("Rest day", systemImage: "bed.double")
                                .foregroundStyle(Color.restBlue)
                        } else {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.title).font(.headline)
                                if !s.exerciseList.isEmpty {
                                    Text(s.exerciseList)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                        Spacer()
                        if !s.isRest {
                            Text(s.exerciseCount == 1 ? "1 lift" : "\(s.exerciseCount) lifts")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            if !muscles.isEmpty {
                Section("Planned sets per cycle") {
                    Text(muscles.map { "\($0.muscle) \($0.sets)" }.joined(separator: " · "))
                        .font(.subheadline)
                }
            }
        }
        .navigationTitle(program.displayName)
    }
}
