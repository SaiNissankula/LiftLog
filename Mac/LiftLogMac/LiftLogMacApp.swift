import LiftLogKit
import SwiftData
import SwiftUI

@main
struct LiftLogMacApp: App {
    private let container: ModelContainer
    private let syncObserver: NSObjectProtocol
    /// Set when the store opened without iCloud, or not at all (#68).
    private let storeProblem: StoreProblem?

    init() {
        (container, storeProblem) = Self.openStore()
        if CloudSync.enabled, storeProblem == nil { SyncMonitor.shared.start() }
        // With iCloud on, the exercise library comes from the phone. Seeding here too would
        // give every exercise twice once both devices sync.
        if !CloudSync.enabled { SeedData.seedIfNeeded(container.mainContext) }
        StoreMaintenance.run(container.mainContext)
        syncObserver = StoreMaintenance.runAfterSyncs(container)
        #if DEBUG
        SampleData.loadIfRequested(container.mainContext)
        WindowSnapshot.scheduleIfRequested()
        SyncReport.scheduleIfRequested(container.mainContext)
        #endif
    }

    private static func openStore() -> (ModelContainer, StoreProblem?) {
        #if DEBUG
        // Samples go in a throwaway store, so screenshots never touch real data.
        if !CloudSync.enabled, CommandLine.arguments.contains("-sample") {
            return (try! LiftLogStore.container(cloud: false, inMemory: true), nil)
        }
        #endif
        return StoreLoader.open(cloud: CloudSync.enabled)
    }

    var body: some Scene {
        WindowGroup("LiftLog") {
            Group {
                if case .cannotOpen = storeProblem { StoreRecoveryView(problem: storeProblem!) } else { ContentView() }
            }
                .safeAreaInset(edge: .top, spacing: 0) { StoreBanner(problem: storeProblem) }
                .frame(minWidth: 980, minHeight: 600)
                .tint(.liftGreen)
        }
        .modelContainer(container)
        .defaultSize(width: 1280, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Routine") { NotificationCenter.default.post(name: .newRoutine, object: nil) }
                    .keyboardShortcut("n")
                Button("New Program") { NotificationCenter.default.post(name: .newProgram, object: nil) }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button("Import Program…") { NotificationCenter.default.post(name: .importProgram, object: nil) }
                    .keyboardShortcut("o")
            }
        }

        Settings {
            SettingsView()
                .modelContainer(container)
        }
    }
}

/// iCloud needs the iCloud capability, which needs a paid developer team. Every build turns it
/// on with the same container as the iPhone app. Debug uses the development environment.
enum CloudSync {
    static var enabled: Bool {
        #if CLOUDKIT
        true
        #else
        false
        #endif
    }
}

extension Notification.Name {
    static let newRoutine = Notification.Name("LiftLogMac.newRoutine")
    static let newProgram = Notification.Name("LiftLogMac.newProgram")
    static let importProgram = Notification.Name("LiftLogMac.importProgram")
}

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("unit") private var unit = WeightUnit.lb.rawValue

    var body: some View {
        Form {
            Picker("Weight unit", selection: Binding(get: { unit }, set: { new in
                UnitSync.choose(WeightUnit(rawValue: new) ?? .lb, in: context)
                context.saveOrReport()
            })) {
                ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            Text("Shared with your iPhone through iCloud. Switching converts everything you've logged.")
                .font(.caption)
                .foregroundStyle(.secondary)
            LabeledContent("iCloud sync", value: CloudSync.enabled ? SyncMonitor.shared.summary : "Off in this build (data stays on this Mac)")
            Link("Privacy Policy", destination: URL(string: "https://github.com/SaiNissankula/LiftLog/blob/main/docs/privacy.md")!)
        }
        .padding(20)
        .frame(width: 420)
    }
}
