import Foundation
import SwiftData

/// What the Mac's library rows carry while they're dragged: the exercise's store identifier as
/// text. Lives here, next to the model, so a test covers it with the same code both apps run.
public enum ExerciseTransfer {
    public static let prefix = "liftlog.exercise:"

    public static func payload(for exercise: Exercise) -> String {
        let data = (try? JSONEncoder().encode(exercise.persistentModelID)) ?? Data()
        return prefix + data.base64EncodedString()
    }

    public static func exercise(from payload: String, in context: ModelContext) -> Exercise? {
        guard payload.hasPrefix(prefix),
              let data = Data(base64Encoded: String(payload.dropFirst(prefix.count))),
              let id = try? JSONDecoder().decode(PersistentIdentifier.self, from: data) else { return nil }
        return context.model(for: id) as? Exercise
    }
}
