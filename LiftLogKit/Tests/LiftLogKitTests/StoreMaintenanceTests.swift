import Foundation
import SwiftData
import Testing
import LiftLogKit

/// The fixes that make a store safe to share across devices before the Production schema (#23).
@Suite("Store maintenance", .serialized)
struct StoreMaintenanceTests {
    let container: ModelContainer
    let context: ModelContext

    init() throws {
        UserDefaults.standard.set("lb", forKey: "unit")
        container = try LiftLogStore.container(cloud: false, inMemory: true)
        context = ModelContext(container)
    }

    @discardableResult
    private func log(_ e: Exercise, weight: Double, reps: Int = 5, distance: Double = 0) -> Workout {
        let w = Workout(name: "W")
        context.insert(w)
        let we = WorkoutExercise(exercise: e, order: 0)
        context.insert(we)
        we.workout = w
        let s = SetEntry(index: 0, weight: weight, reps: reps, distance: distance)
        context.insert(s)
        s.workoutExercise = we
        s.completedAt = Date()
        w.endedAt = Date()
        return w
    }

    // MARK: #66

    @Test func twoSeededLibrariesMergeIntoOneWithoutLosingHistory() throws {
        SeedData.seedIfNeeded(context)
        let first = try #require(try context.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Bench Press" })
        // Another device seeded its own copy before syncing, and logged on it.
        let copy = Exercise(name: "Bench Press", equipment: .barbell, primary: ["Chest"], barWeight: 45)
        copy.seedKey = "bench-press"
        copy.createdAt = first.createdAt.addingTimeInterval(60)
        context.insert(copy)
        let w = log(copy, weight: 225)
        try context.save()

        StoreMaintenance.run(context)
        let benches = try context.fetch(FetchDescriptor<Exercise>()).filter { $0.name == "Bench Press" }
        #expect(benches.count == 1)
        #expect(benches.first === first)
        #expect(w.ordered.first?.exercise === first)
        #expect(w.completedSets.count == 1)
        #expect(first.best(.weight)?.value == 225)
    }

    @Test func deletingAnExerciseKeepsItsHistory() throws {
        let e = Exercise(name: "Curl", equipment: .dumbbell, primary: ["Biceps"])
        context.insert(e)
        let w = log(e, weight: 30)
        try context.save()
        context.delete(e)
        try context.save()
        #expect(w.completedSets.count == 1)
        #expect(w.ordered.first?.name == "Curl")
    }

    @Test func duplicateUIDsFromTheMigrationAreRepaired() throws {
        let a = Exercise(name: "A", equipment: .barbell, primary: ["Chest"])
        let b = Exercise(name: "B", equipment: .barbell, primary: ["Chest"])
        context.insert(a); context.insert(b)
        b.uid = a.uid
        StoreMaintenance.fixDuplicateUIDs(context, force: true)
        #expect(a.uid != b.uid)
    }

    @Test func builtInsGetStableKeys() {
        #expect(SeedData.key("Farmer's Carry") == "farmers-carry")
        #expect(SeedData.key("Single-Arm Dumbbell Press") == "single-arm-dumbbell-press")
    }

    // MARK: #72

    @Test func editingAnExerciseDoesntRewriteFinishedWorkouts() throws {
        let e = Exercise(name: "DB Press", equipment: .dumbbell, primary: ["Chest"])
        context.insert(e)
        let w = log(e, weight: 50, reps: 10)
        #expect(w.volume == 1000)
        e.singleBell = true
        e.name = "Single DB Press"
        e.tracking = .distance
        #expect(w.volume == 1000)
        #expect(w.ordered.first?.name == "DB Press")
        #expect(w.completedSets.first?.isDistance == false)
    }

    @Test func oldRowsGetASnapshotFromTheLiveExercise() throws {
        let e = Exercise(name: "Row", equipment: .dumbbell, primary: ["Back"])
        context.insert(e)
        let w = log(e, weight: 40)
        let we = try #require(w.ordered.first)
        we.exerciseName = ""; we.bellsAtLog = 0; we.trackingAtLog = nil
        try context.save()
        StoreMaintenance.backfillSnapshots(context)
        #expect(we.exerciseName == "Row")
        #expect(we.bellsAtLog == 2)
    }

    // MARK: #65

    @Test func switchingUnitsConvertsWhatsLoggedAndStampsIt() throws {
        let e = Exercise(name: "Squat", equipment: .barbell, primary: ["Quads"], barWeight: 45)
        context.insert(e)
        let w = log(e, weight: 225)
        w.unitRaw = nil   // logged before units were recorded: lb
        try context.save()

        UnitSync.choose(.kg, in: context)
        #expect(Units.current == .kg)
        #expect(w.unitRaw == "kg")
        #expect(abs((w.completedSets.first?.weight ?? 0) - 102.058) < 0.01)
        #expect(e.barWeight == 20)

        UnitSync.choose(.lb, in: context)
        #expect(abs((w.completedSets.first?.weight ?? 0) - 225) < 0.0001)
        UserDefaults.standard.set("lb", forKey: "unit")
    }

    @Test func aDeviceSetToKgFollowsTheSharedSetting() throws {
        let e = Exercise(name: "Bench", equipment: .barbell, primary: ["Chest"])
        context.insert(e)
        log(e, weight: 225)
        context.insert(SyncedSettings(unit: .lb, changedAt: Date(timeIntervalSince1970: 100)))
        // This device has kg in its own preferences, and a stale row of its own.
        UserDefaults.standard.set("kg", forKey: "unit")
        context.insert(SyncedSettings(unit: .kg, changedAt: .distantPast))
        try context.save()

        #expect(UnitSync.reconcile(context) == .lb)
        #expect(Units.current == .lb)
        #expect(e.workoutExercises?.first?.completedSets.first?.weight == 225)
    }

    @Test func recordsAndDistancesConvertToo() throws {
        let e = Exercise(name: "Carry", equipment: .dumbbell, primary: ["Forearms"], tracking: .distance)
        context.insert(e)
        let w = log(e, weight: 70, reps: 0, distance: 40)
        Records.rebuild(e, context: context)
        try context.save()
        UnitSync.choose(.kg, in: context)
        let set = try #require(w.completedSets.first)
        #expect(abs(set.distance - 36.576) < 0.001)
        let longest = try #require(e.best(.distance))
        #expect(abs(longest.value - 36.576) < 0.001)
        #expect(longest.unitRaw == "kg")
        UserDefaults.standard.set("lb", forKey: "unit")
    }
}

extension StoreMaintenanceTests {
    @Test func aKgDeviceMeetingOldLbDataKeepsItInLb() throws {
        let e = Exercise(name: "Bench", equipment: .barbell, primary: ["Chest"])
        context.insert(e)
        let w = log(e, weight: 225)
        w.unitRaw = nil
        UserDefaults.standard.set("kg", forKey: "unit")
        try context.save()
        #expect(UnitSync.reconcile(context) == .lb)
        #expect(w.completedSets.first?.weight == 225)
        #expect(w.unitRaw == "lb")
    }
}

/// #68: the store never crashes the app.
@Suite("Store health", .serialized)
struct StoreHealthTests {
    @Test func aCorruptStoreFileOpensTheRecoveryStateInsteadOfCrashing() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appending(path: "default.store")
        try Data("this is not a database".utf8).write(to: url)
        let (container, problem) = StoreLoader.open(cloud: false, url: url)
        guard case .cannotOpen = problem else { Issue.record("expected cannotOpen, got \(String(describing: problem))"); return }
        // The empty store still works, so the app can show the recovery screen.
        let ctx = ModelContext(container)
        ctx.insert(Routine(name: "x"))
        #expect(throws: Never.self) { try ctx.save() }
    }

    @Test func aHealthyStoreOpensWithNoProblem() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).store")
        let (_, problem) = StoreLoader.open(cloud: false, url: url)
        #expect(problem == nil)
    }

    @Test func aFailedSaveIsReported() throws {
        SaveReporter.shared.dismiss()
        SaveReporter.shared.report(NSError(domain: "test", code: 1), while: "this workout")
        #expect(SaveReporter.shared.lastError?.contains("this workout") == true)
        SaveReporter.shared.dismiss()
    }
}

@Suite("Default weight unit")
struct DefaultUnitTests {
    @Test func usRegionIsPoundsEvenWithMetricSetting() {
        #expect(Units.defaultUnit(for: Locale(identifier: "en_US")) == .lb)
        #expect(Units.defaultUnit(for: Locale(identifier: "en_US@measure=metric")) == .lb)
    }

    @Test func metricRegionsAreKilograms() {
        #expect(Units.defaultUnit(for: Locale(identifier: "en_GB")) == .kg)
        #expect(Units.defaultUnit(for: Locale(identifier: "de_DE")) == .kg)
        #expect(Units.defaultUnit(for: Locale(identifier: "en_IN")) == .kg)
    }
}
