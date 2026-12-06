import SwiftUI

/// A line across the top when iCloud is off or a save failed. Inline, never a popup (#68).
struct StoreBanner: View {
    let problem: StoreProblem?
    @State private var reporter = SaveReporter.shared
    @State private var hideSyncNote = false

    var body: some View {
        VStack(spacing: 0) {
            if case .syncOff = problem, !hideSyncNote {
                line(problem!.message, icon: "icloud.slash", tint: .orange) { hideSyncNote = true }
            }
            if let error = reporter.lastError {
                line(error, icon: "exclamationmark.triangle.fill", tint: .red) { reporter.dismiss() }
            }
        }
    }

    private func line(_ text: String, icon: String, tint: Color, dismiss: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(text).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
            Button("Dismiss", systemImage: "xmark", action: dismiss)
                .labelStyle(.iconOnly).buttonStyle(.borderless).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(tint.opacity(0.12))
        .accessibilityElement(children: .combine)
    }
}

/// Shown instead of the app when the data can't be opened: what happened, and a way to keep a
/// copy of the data file. Nothing is saved until LiftLog opens normally again.
struct StoreRecoveryView: View {
    let problem: StoreProblem

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Your data didn't open", systemImage: "externaldrive.badge.exclamationmark")
                .font(.title2.bold())
            Text(problem.message).foregroundStyle(.secondary)
            if FileManager.default.fileExists(atPath: StoreLoader.defaultStoreURL.path) {
                ShareLink(item: StoreLoader.defaultStoreURL) {
                    Label("Share the data file", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.borderedProminent)
            }
            Text("Close LiftLog from the app switcher and open it again. If it still won't open, send the data file to yourself so nothing is lost.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(28)
        .frame(maxWidth: 560, maxHeight: .infinity)
    }
}
