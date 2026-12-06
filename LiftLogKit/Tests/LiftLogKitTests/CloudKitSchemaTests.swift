import Foundation
import SwiftData
import Testing
import LiftLogKit

/// iCloud (CloudKit) sync only works with a model that follows its rules. If one of these
/// fails, the app still runs locally, but sync silently refuses to start once signing allows it.
@Suite("iCloud-ready data model")
struct CloudKitSchemaTests {
    let entities = LiftLogStore.schema.entities

    @Test func everyAttributeIsOptionalOrHasADefault() {
        for e in entities {
            for a in e.attributes {
                #expect(a.isOptional || a.defaultValue != nil, "\(e.name).\(a.name) needs a default value or to be optional")
            }
        }
    }

    @Test func noUniqueConstraints() {
        for e in entities {
            #expect(e.uniquenessConstraints.isEmpty, "\(e.name) has a uniqueness constraint")
            for a in e.attributes { #expect(!a.isUnique, "\(e.name).\(a.name) is unique") }
        }
    }

    @Test func everyRelationshipIsOptional() {
        for e in entities {
            for r in e.relationships {
                #expect(r.isOptional, "\(e.name).\(r.name) must be optional")
            }
        }
    }

    @Test func everyRelationshipHasAnInverse() {
        for e in entities {
            for r in e.relationships {
                // The inverse may be declared on either side.
                let target = entities.first { $0.name == r.destination }
                let pointsBack = target?.relationships.contains { $0.destination == e.name && $0.inverseName == r.name } ?? false
                #expect(r.inverseName != nil || pointsBack, "\(e.name).\(r.name) has no inverse")
            }
        }
    }

    @Test func noDenyDeleteRules() {
        for e in entities {
            for r in e.relationships {
                #expect(r.deleteRule != .deny, "\(e.name).\(r.name) uses .deny")
            }
        }
    }

    @Test func coversEveryModel() {
        #expect(Set(entities.map(\.name)) == ["Exercise", "Routine", "RoutineExercise", "Workout",
                                              "WorkoutExercise", "SetEntry", "PersonalRecord",
                                              "Program", "ProgramVersion", "ProgramSlot", "SyncedSettings"])
    }

    /// Turning iCloud on later reopens the same store file. Data written with sync off must
    /// still be there when it's reopened, which is what CloudKit then uploads.
    @Test func localDataSurvivesReopeningTheStore() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "liftlog-\(UUID().uuidString).store")
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            let container = try ModelContainer(for: LiftLogStore.schema,
                                               configurations: ModelConfiguration(schema: LiftLogStore.schema, url: url,
                                                                                  cloudKitDatabase: .none))
            let ctx = ModelContext(container)
            let ex = Exercise(name: "Bench", equipment: .barbell, primary: ["Chest"])
            ctx.insert(ex)
            let r = Routine(name: "Push")
            ctx.insert(r)
            r.insert(ex, in: ctx)
            try ctx.save()
        }
        let reopened = try ModelContainer(for: LiftLogStore.schema,
                                          configurations: ModelConfiguration(schema: LiftLogStore.schema, url: url,
                                                                             cloudKitDatabase: .none))
        let routines = try ModelContext(reopened).fetch(FetchDescriptor<Routine>())
        #expect(routines.map(\.name) == ["Push"])
        #expect(routines.first?.orderedItems.first?.exercise?.name == "Bench")
    }
}
