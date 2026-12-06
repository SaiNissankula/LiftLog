import Foundation
import SwiftData

/// The one store definition both apps open. Same schema + same iCloud container = shared data.
public enum LiftLogStore {
    /// iCloud container both the iPhone and the Mac app sync through.
    public static let cloudContainer = "iCloud.com.sainissankula.liftlog"

    public static let models: [any PersistentModel.Type] = [
        Exercise.self, Routine.self, RoutineExercise.self, Workout.self,
        WorkoutExercise.self, SetEntry.self, PersonalRecord.self,
        Program.self, ProgramVersion.self, ProgramSlot.self, SyncedSettings.self,
    ]

    public static var schema: Schema { Schema(models) }

    /// - Parameters:
    ///   - cloud: sync through iCloud. Needs the iCloud capability, which needs a paid developer team.
    ///   - inMemory: a throwaway store, for tests and previews.
    ///   - url: a store file other than the default one, for tests that reopen a saved store.
    public static func container(cloud: Bool, inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let database: ModelConfiguration.CloudKitDatabase = cloud && !inMemory ? .private(cloudContainer) : .none
        let config = if let url {
            ModelConfiguration(schema: schema, url: url, cloudKitDatabase: database)
        } else {
            ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: database)
        }
        return try ModelContainer(for: schema, configurations: config)
    }
}
