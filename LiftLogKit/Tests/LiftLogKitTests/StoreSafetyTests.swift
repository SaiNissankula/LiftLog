import Foundation
import SwiftData
import Testing
import LiftLogKit

/// Guards for the data both apps share through iCloud. The phone and the Mac must open the same
/// store, a model change must be deliberate, and nothing CloudKit can't take back may ship.
///
/// To accept a deliberate model change, run with `LIFTLOG_UPDATE_SNAPSHOTS=1 swift test` and commit
/// the updated files in `Fixtures/`. `schema-production.txt` is different: update it by hand only
/// after deploying that schema to CloudKit Production.
@Suite("Store safety", .serialized)
struct StoreSafetyTests {
    static let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "Fixtures")
    static var updating: Bool { ProcessInfo.processInfo.environment["LIFTLOG_UPDATE_SNAPSHOTS"] == "1" }

    /// One line per attribute and relationship, sorted, so a diff shows exactly what changed.
    static func describe(_ schema: Schema) -> [String] {
        var lines: [String] = []
        for e in schema.entities {
            for a in e.attributes {
                lines.append("\(e.name).\(a.name): \(a.valueType)\(a.isOptional ? "?" : "")")
            }
            for r in e.relationships {
                lines.append("\(e.name).\(r.name) -> \(r.destination)\(r.isToOneRelationship ? "" : "[]")")
            }
        }
        return lines.sorted()
    }

    static func read(_ name: String) throws -> [String] {
        try String(contentsOf: fixtures.appending(path: name), encoding: .utf8)
            .split(separator: "\n").map(String.init).filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }

    // MARK: Schema snapshot

    @Test func schemaMatchesTheSnapshot() throws {
        let current = Self.describe(LiftLogStore.schema)
        let file = Self.fixtures.appending(path: "schema.txt")
        if Self.updating {
            try (["# The shared data model. Regenerate with LIFTLOG_UPDATE_SNAPSHOTS=1 swift test."] + current)
                .joined(separator: "\n").appending("\n").write(to: file, atomically: true, encoding: .utf8)
        }
        let snapshot = try Self.read("schema.txt")
        let added = Set(current).subtracting(snapshot).sorted()
        let removed = Set(snapshot).subtracting(current).sorted()
        #expect(added.isEmpty && removed.isEmpty, """
            The data model changed. If that's on purpose, run LIFTLOG_UPDATE_SNAPSHOTS=1 swift test and commit Fixtures/schema.txt.
            Added: \(added)
            Removed: \(removed)
            """)
    }

    // MARK: Additive-only CloudKit changes

    /// CloudKit Production can't delete or retype a field once deployed. Everything in the
    /// deployed schema has to still be there, with the same type. New fields are fine.
    @Test func onlyAdditiveChangesSinceTheProductionSchema() throws {
        let deployed = try Self.read("schema-production.txt")
        let current = Set(Self.describe(LiftLogStore.schema))
        let missing = deployed.filter { !current.contains($0) }
        #expect(missing.isEmpty, """
            These fields are in the CloudKit Production schema but were removed, renamed or retyped. \
            CloudKit can't take that back: add a new field instead and leave the old one.
            \(missing)
            """)
    }

    // MARK: Migration from a saved store

    /// Opens a store saved by an earlier build with today's model and checks nothing was lost.
    @Test func opensTheStoreSavedByTheFirstVersion() throws {
        let saved = Self.fixtures.appending(path: "store-v1")
        if Self.updating, !FileManager.default.fileExists(atPath: saved.appending(path: "default.store").path) {
            try FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
            try SavedStore.write(to: saved.appending(path: "default.store"))
        }
        let copy = FileManager.default.temporaryDirectory.appending(path: "liftlog-migration-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: saved, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }

        let container = try LiftLogStore.container(cloud: false, url: copy.appending(path: "default.store"))
        try SavedStore.check(ModelContext(container))
    }

    // MARK: Mac ↔ phone round trip

    /// The Mac builds a routine by dragging exercises in; the phone opens the same store later.
    /// Writes with one container, reopens with another, and checks the routine survived intact.
    @Test func routineBuiltOnTheMacReadsBackOnThePhone() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "liftlog-roundtrip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "default.store")

        do { // The Mac: drag payloads from the library, dropped into a new routine.
            let mac = ModelContext(try LiftLogStore.container(cloud: false, url: url))
            let ohp = Exercise(name: "Overhead Press", equipment: .barbell, primary: ["Shoulders"])
            let row = Exercise(name: "Chest-Supported Row", equipment: .dumbbell, primary: ["Back"])
            let curl = Exercise(name: "Curl", equipment: .dumbbell, primary: ["Biceps"])
            [ohp, row, curl].forEach(mac.insert)
            try mac.save()
            let routine = Routine(name: "Upper A")
            mac.insert(routine)
            for ex in [curl, ohp, row] { // dropped out of order, then rearranged
                let dropped = try #require(ExerciseTransfer.exercise(from: ExerciseTransfer.payload(for: ex), in: mac))
                routine.insert(dropped, in: mac)
            }
            routine.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
            routine.orderedItems[0].targetSets = 5
            routine.orderedItems[0].restSeconds = 180
            routine.toggleSuperset(routine.orderedItems[1])
            try mac.save()
        }

        // The phone: a separate container on the same store.
        let phone = ModelContext(try LiftLogStore.container(cloud: false, url: url))
        let loaded = try #require(try phone.fetch(FetchDescriptor<Routine>()).first)
        #expect(loaded.orderedItems.map { $0.exercise?.name } == ["Overhead Press", "Chest-Supported Row", "Curl"])
        #expect(loaded.orderedItems[0].targetSets == 5)
        #expect(loaded.orderedItems[0].restSeconds == 180)
        #expect(loaded.blocks.map(\.count) == [1, 2], "row and curl stay a superset")
        #expect(try phone.fetchCount(FetchDescriptor<Exercise>()) == 3, "no duplicate exercises")
    }

    @Test func dragPayloadRejectsOtherText() throws {
        let ctx = ModelContext(try LiftLogStore.container(cloud: false, inMemory: true))
        #expect(ExerciseTransfer.exercise(from: "Bench Press", in: ctx) == nil)
        #expect(ExerciseTransfer.exercise(from: ExerciseTransfer.prefix + "not-base64", in: ctx) == nil)
    }
}

/// The contents of `Fixtures/store-v1`, written once by the first shared model and never changed.
enum SavedStore {
    static func write(to url: URL) throws {
        let ctx = ModelContext(try LiftLogStore.container(cloud: false, url: url))
        let bench = Exercise(name: "Bench Press", equipment: .barbell, primary: ["Chest"])
        let split = Exercise(name: "Bulgarian Split Squat", equipment: .dumbbell, primary: ["Quads"])
        split.unilateral = true
        let carry = Exercise(name: "Farmer's Carry", equipment: .dumbbell, primary: ["Grip"])
        carry.tracking = .distance
        [bench, split, carry].forEach(ctx.insert)

        let routine = Routine(name: "Full Body")
        routine.notes = "v1 fixture"
        ctx.insert(routine)
        routine.insert(bench, in: ctx).targetSets = 5
        routine.insert(split, in: ctx)
        routine.insert(carry, in: ctx)
        routine.toggleSuperset(routine.orderedItems[1])

        let w = Workout(name: "Full Body", routine: routine)
        w.startedAt = Date(timeIntervalSince1970: 1_800_000_000)
        w.endedAt = w.startedAt.addingTimeInterval(3600)
        w.notes = "felt strong"
        ctx.insert(w)
        let we = WorkoutExercise(exercise: bench, order: 0)
        we.workout = w
        ctx.insert(we)
        for (i, (weight, reps)) in [(135.0, 5), (185.0, 5), (185.0, 5)].enumerated() {
            let s = SetEntry(index: i, kind: i == 0 ? .warmup : .working, weight: weight, reps: reps, rpe: i == 2 ? 8 : nil)
            s.completedAt = w.startedAt.addingTimeInterval(Double(i) * 180)
            s.workoutExercise = we
            ctx.insert(s)
            if i == 2 { ctx.insert(PersonalRecord(exercise: bench, set: s, kind: .weight, value: 185)) }
        }
        try ctx.save()
    }

    static func check(_ ctx: ModelContext) throws {
        let routine = try #require(try ctx.fetch(FetchDescriptor<Routine>()).first)
        #expect(routine.name == "Full Body" && routine.notes == "v1 fixture")
        #expect(routine.orderedItems.map { $0.exercise?.name } == ["Bench Press", "Bulgarian Split Squat", "Farmer's Carry"])
        #expect(routine.orderedItems[0].targetSets == 5)
        #expect(routine.blocks.map(\.count) == [1, 2])

        let exercises = try ctx.fetch(FetchDescriptor<Exercise>())
        #expect(exercises.count == 3)
        #expect(exercises.first { $0.name == "Bulgarian Split Squat" }?.unilateral == true)
        #expect(exercises.first { $0.name == "Farmer's Carry" }?.tracking == .distance)

        let workout = try #require(try ctx.fetch(FetchDescriptor<Workout>()).first)
        #expect(workout.notes == "felt strong" && workout.routine === routine)
        let sets = try #require(workout.ordered.first).orderedSets
        #expect(sets.map(\.weight) == [135, 185, 185])
        #expect(sets.map(\.kind) == [.warmup, .working, .working])
        #expect(sets.last?.rpe == 8)
        #expect(sets.allSatisfy { $0.isCompleted })
        #expect(try ctx.fetchCount(FetchDescriptor<PersonalRecord>()) == 1)
    }
}
