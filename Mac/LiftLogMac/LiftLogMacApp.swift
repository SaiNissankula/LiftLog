import LiftLogKit
import SwiftData
import SwiftUI

@main
struct LiftLogMacApp: App {
    private let container: ModelContainer

    init() {
        do {
            #if DEBUG
            // Samples go in a throwaway store, so screenshots never touch real data.
            let sample = !CloudSync.enabled && CommandLine.arguments.contains("-sample")
            #else
            let sample = false
            #endif
            container = try LiftLogStore.container(cloud: CloudSync.enabled, inMemory: sample)
        } catch {
            fatalError("Could not open the LiftLog store: \(error)")
        }
        // With iCloud on, the exercise library comes from the phone. Seeding here too would
        // give every exercise twice once both devices sync.
        if !CloudSync.enabled { SeedData.seedIfNeeded(container.mainContext) }
        #if DEBUG
        SampleData.loadIfRequested(container.mainContext)
        WindowSnapshot.scheduleIfRequested()
        SyncReport.scheduleIfRequested(container.mainContext)
        #endif
    }

    var body: some Scene {
        WindowGroup("LiftLog") {
            ContentView()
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
            }
        }

        Settings {
            SettingsView()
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
}

struct SettingsView: View {
    @AppStorage("unit") private var unit = WeightUnit.lb.rawValue

    var body: some View {
        Form {
            Picker("Weight unit", selection: $unit) {
                ForEach(WeightUnit.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            .pickerStyle(.segmented)
            Text("Use the same unit as on your iPhone. Weights are stored as numbers in that unit.")
                .font(.caption)
                .foregroundStyle(.secondary)
            LabeledContent("iCloud sync", value: CloudSync.enabled ? "On" : "Off in this build (data stays on this Mac)")
        }
        .padding(20)
        .frame(width: 420)
    }
}
