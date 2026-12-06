import Messages
import Observation
import SwiftUI
import UIKit

@objc(MessagesViewController)
final class MessagesViewController: MSMessagesAppViewController {
    private let model = MessagesDrawerModel()
    private var hosting: UIHostingController<MessagesRootView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        model.onSend = { [weak self] snapshot in self?.insertProgramMessage(snapshot) }
        model.onOpenInApp = { [weak self] shared in self?.openInLiftLog(shared) }
        model.onOpenRoutines = { [weak self] in self?.openLiftLogRoutines() }

        let root = MessagesRootView(model: model)
        let hc = UIHostingController(rootView: root)
        addChild(hc)
        hc.view.translatesAutoresizingMaskIntoConstraints = false
        hc.view.backgroundColor = .systemBackground
        view.addSubview(hc.view)
        NSLayoutConstraint.activate([
            hc.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hc.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            hc.view.topAnchor.constraint(equalTo: view.topAnchor),
            hc.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        hc.didMove(toParent: self)
        hosting = hc
    }

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        model.reload()
        handleSelectedMessage(conversation.selectedMessage)
    }

    override func didSelect(_ message: MSMessage, conversation: MSConversation) {
        super.didSelect(message, conversation: conversation)
        handleSelectedMessage(message)
    }

    override func didTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.didTransition(to: presentationStyle)
        model.isExpanded = (presentationStyle == .expanded)
    }

    private func handleSelectedMessage(_ message: MSMessage?) {
        guard let message, let url = message.url,
              let incoming = try? SharedProgram.decode(from: url) else {
            model.tappedMessageProgram = nil
            return
        }
        model.tappedMessageProgram = incoming
        // Tapping a sent/received bubble hands off straight to LiftLog's inline confirmation.
        // Tapping an unsent draft in the compose bar (`isPending`) stays here as a preview.
        if !message.isPending {
            openInLiftLog(incoming)
        }
    }

    private func insertProgramMessage(_ snapshot: SharedProgramSnapshot) {
        guard let conversation = activeConversation,
              let message = try? ProgramMessage.make(for: snapshot.program) else { return }
        conversation.insert(message) { _ in }
        if presentationStyle == .expanded {
            requestPresentationStyle(.compact)
        }
    }

    private func openInLiftLog(_ program: SharedProgram) {
        ProgramSnapshotStore.savePendingImport(program)
        guard let url = try? program.appImportURL() else { return }
        extensionContext?.open(url) { [weak self] opened in
            if opened {
                Task { @MainActor in self?.dismiss() }
            }
        }
    }

    private func openLiftLogRoutines() {
        guard let url = URL(string: "\(SharedProgram.urlScheme)://routines") else { return }
        extensionContext?.open(url) { [weak self] opened in
            if opened {
                Task { @MainActor in self?.dismiss() }
            }
        }
    }
}

@Observable
final class MessagesDrawerModel {
    var snapshots: [SharedProgramSnapshot] = []
    var tappedMessageProgram: SharedProgram?
    var isExpanded = false

    var onSend: ((SharedProgramSnapshot) -> Void)?
    var onOpenInApp: ((SharedProgram) -> Void)?
    var onOpenRoutines: (() -> Void)?

    func reload() {
        snapshots = ProgramSnapshotStore.loadSnapshots()
    }
}

struct MessagesRootView: View {
    let model: MessagesDrawerModel

    private static let liftGreenText = Color(UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.32, green: 0.78, blue: 0.20, alpha: 1)
            : UIColor(red: 0.18, green: 0.49, blue: 0.20, alpha: 1)
    })

    private static let restBlue = Color(UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.62, green: 0.76, blue: 1.0, alpha: 1)
            : UIColor(red: 0.17, green: 0.34, blue: 0.59, alpha: 1)
    })

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let incoming = model.tappedMessageProgram {
                    selectedMessageCard(incoming)
                }

                HStack(alignment: .firstTextBaseline) {
                    Text("SHARE A PROGRAM")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(Self.liftGreenText)
                    Spacer()
                    if !model.snapshots.isEmpty {
                        Text("Tap to insert")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if model.snapshots.isEmpty {
                    emptyState
                } else {
                    ForEach(model.snapshots) { snapshot in
                        programRow(snapshot)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .tint(.liftGreen)
    }

    private func selectedMessageCard(_ shared: SharedProgram) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SHARED PROGRAM")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(Self.liftGreenText)
            Text(shared.displayName)
                .font(.headline)
            Text(shared.summaryLine)
                .font(.caption)
                .foregroundStyle(.secondary)
            Button {
                model.onOpenInApp?(shared)
            } label: {
                Label("Open in LiftLog", systemImage: "arrow.up.forward.app.fill")
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .tint(.liftGreen)
            .foregroundStyle(.black)
        }
        .padding(12)
        .background(Color.liftGreen.opacity(0.12), in: .rect(cornerRadius: 14))
    }

    private func programRow(_ snapshot: SharedProgramSnapshot) -> some View {
        let shared = snapshot.program
        let slots = shared.slotSummaries
        return Button {
            model.onSend?(snapshot)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(shared.displayName)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    if snapshot.isActive {
                        Text("ACTIVE")
                            .font(.caption2.weight(.heavy))
                            .foregroundStyle(Self.liftGreenText)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.liftGreen.opacity(0.22), in: .capsule)
                    }
                    Spacer()
                    Label("Send", systemImage: "arrow.up.circle.fill")
                        .labelStyle(.titleAndIcon)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Self.liftGreenText)
                }

                Text(shared.summaryLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 3) {
                    ForEach(slots, id: \.index) { slot in
                        Capsule()
                            .fill(slot.isRest ? Self.restBlue.opacity(0.55) : Color.liftGreen)
                            .frame(height: 5)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(snapshot.isActive ? Color.liftGreen.opacity(0.4) : Color.clear, lineWidth: 1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No programs ready to share yet.")
                .font(.subheadline.weight(.semibold))
            Text("Build a cycle of routines in LiftLog first, then pick it here to send as an iMessage card.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("Open LiftLog") {
                model.onOpenRoutines?()
            }
            .buttonStyle(.borderedProminent)
            .tint(.liftGreen)
            .foregroundStyle(.black)
            .font(.subheadline.weight(.semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 14))
    }
}
