import CoreData
import Foundation
import SwiftData

/// Settings that belong to the data rather than the device, so every device reads the numbers the
/// same way. Today that's the weight unit (#65). There should be one row; if two devices each made
/// one before syncing, the most recently changed wins (then the oldest).
@Model
public final class SyncedSettings {
    public var uid: String = UUID().uuidString
    public var unitRaw: String = WeightUnit.lb.rawValue
    /// When the unit was last chosen. A row made only to hold a default uses `distantPast`, so any
    /// real choice beats it.
    public var changedAt: Date = Date.distantPast
    public var createdAt: Date = Date()

    public init(unit: WeightUnit, changedAt: Date) {
        self.unitRaw = unit.rawValue
        self.changedAt = changedAt
        self.createdAt = Date()
    }

    public var unit: WeightUnit { WeightUnit(rawValue: unitRaw) ?? .lb }
}

public extension WeightUnit {
    /// Stored rows from before units were recorded are lb (#65).
    static func stored(_ raw: String?) -> WeightUnit { raw.flatMap(WeightUnit.init(rawValue:)) ?? .lb }

    /// Converts a weight from this unit to `other`.
    func convert(_ weight: Double, to other: WeightUnit) -> Double {
        guard self != other else { return weight }
        return self == .lb ? weight * 0.45359237 : weight / 0.45359237
    }

    /// Converts a carry distance: yards go with lb, meters with kg.
    func convertDistance(_ d: Double, to other: WeightUnit) -> Double {
        guard self != other else { return d }
        return self == .lb ? d * 0.9144 : d / 0.9144
    }
}

/// Keeps every stored weight in one unit, the one in `SyncedSettings` (#65). Every workout,
/// record and exercise also carries the unit it's in, so nothing in the store is ambiguous.
public enum UnitSync {
    /// The settings row that wins, if there is one.
    public static func settings(in context: ModelContext) -> SyncedSettings? {
        let all = (try? context.fetch(FetchDescriptor<SyncedSettings>())) ?? []
        return all.min { a, b in
            a.changedAt != b.changedAt ? a.changedAt > b.changedAt : a.createdAt < b.createdAt
        }
    }

    /// Makes the device's unit match the data, and converts anything stored in another unit.
    /// Run at launch and after a sync. Returns the unit in force.
    @discardableResult
    public static func reconcile(_ context: ModelContext) -> WeightUnit {
        let target: WeightUnit
        if let s = settings(in: context) {
            target = s.unit
        } else {
            // First run with this build: the unit the data is already in. Rows from before
            // units were recorded are lb, whatever this device's own setting says, so a Mac left
            // on kg can't convert the phone's history.
            var latest = FetchDescriptor<Workout>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
            latest.fetchLimit = 1
            if let w = (try? context.fetch(latest))?.first {
                target = WeightUnit.stored(w.unitRaw)
            } else {
                target = Units.current
            }
            context.insert(SyncedSettings(unit: target, changedAt: .distantPast))
        }
        UserDefaults.standard.set(target.rawValue, forKey: "unit")
        convertAll(to: target, in: context)
        return target
    }

    /// The user picked a unit: record it for every device and convert what's stored.
    public static func choose(_ unit: WeightUnit, in context: ModelContext, now: Date = Date()) {
        if let s = settings(in: context) {
            s.unitRaw = unit.rawValue
            s.changedAt = now
        } else {
            context.insert(SyncedSettings(unit: unit, changedAt: now))
        }
        reconcile(context)
    }

    /// Converts every workout, record and exercise not already in `target`, and stamps it.
    static func convertAll(to target: WeightUnit, in context: ModelContext) {
        let t = target.rawValue
        for w in (try? context.fetch(FetchDescriptor<Workout>(predicate: #Predicate { $0.unitRaw == nil || $0.unitRaw != t }))) ?? [] {
            let from = WeightUnit.stored(w.unitRaw)
            for we in w.exercises ?? [] {
                for s in we.sets ?? [] {
                    s.weight = from.convert(s.weight, to: target)
                    s.distance = from.convertDistance(s.distance, to: target)
                }
            }
            w.unitRaw = t
        }
        for r in (try? context.fetch(FetchDescriptor<PersonalRecord>(predicate: #Predicate { $0.unitRaw == nil || $0.unitRaw != t }))) ?? [] {
            let from = WeightUnit.stored(r.unitRaw)
            r.value = r.kind == .distance ? from.convertDistance(r.value, to: target) : from.convert(r.value, to: target)
            r.weight = from.convert(r.weight, to: target)
            r.unitRaw = t
        }
        for e in (try? context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.unitRaw == nil || $0.unitRaw != t }))) ?? [] {
            let from = WeightUnit.stored(e.unitRaw)
            // A standard bar or a default step becomes the new unit's standard, not 20.41 kg.
            if e.barWeight == from.defaultBar { e.barWeight = target.defaultBar }
            else { e.barWeight = from.convert(e.barWeight, to: target) }
            if e.stackStep > 0 { e.stackStep = from.convert(e.stackStep, to: target) }
            e.unitRaw = t
        }
    }
}

/// Repairs and merges that keep a store made by several devices consistent. Safe to run often.
public enum StoreMaintenance {
    /// Everything, in order. Run at launch and after each sync from iCloud.
    public static func run(_ context: ModelContext) {
        // Before the uid repair, which would otherwise split a phone/watch pair of one workout.
        dropHandedOffCopies(context)
        fixDuplicateUIDs(context)
        SeedData.assignSeedKeys(context)
        mergeDuplicateBuiltIns(context)
        backfillSnapshots(context)
        UnitSync.reconcile(context)
        context.saveOrReport()
    }

    /// Rows that existed before `uid` was added all got the same default value when the store
    /// migrated. Gives every duplicate a fresh one. Checked once per device.
    public static func fixDuplicateUIDs(_ context: ModelContext, force: Bool = false) {
        let key = "uidRepair1"
        guard force || !UserDefaults.standard.bool(forKey: key) else { return }
        func repair<T: PersistentModel>(_ type: T.Type, _ uid: ReferenceWritableKeyPath<T, String>) {
            var seen = Set<String>()
            for row in (try? context.fetch(FetchDescriptor<T>())) ?? [] {
                if !seen.insert(row[keyPath: uid]).inserted {
                    row[keyPath: uid] = UUID().uuidString
                    seen.insert(row[keyPath: uid])
                }
            }
        }
        repair(Exercise.self, \.uid)
        repair(Routine.self, \.uid)
        repair(RoutineExercise.self, \.uid)
        repair(Workout.self, \.uid)
        repair(WorkoutExercise.self, \.uid)
        repair(SetEntry.self, \.uid)
        repair(PersonalRecord.self, \.uid)
        repair(Program.self, \.uid)
        repair(ProgramVersion.self, \.uid)
        repair(ProgramSlot.self, \.uid)
        repair(SyncedSettings.self, \.uid)
        UserDefaults.standard.set(true, forKey: key)
    }

    /// Two devices that each seeded the library before syncing end up with two of every built-in.
    /// Keeps the oldest of each, moves history, routines and records onto it, then deletes the
    /// rest (#66). Never relies on a cascade.
    public static func mergeDuplicateBuiltIns(_ context: ModelContext) {
        let all = (try? context.fetch(FetchDescriptor<Exercise>(predicate: #Predicate { $0.seedKey != nil }))) ?? []
        var merged = false
        for (_, group) in Dictionary(grouping: all, by: { $0.seedKey! }) where group.count > 1 {
            let sorted = group.sorted { $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.uid < $1.uid }
            let keep = sorted[0]
            for dup in sorted.dropFirst() {
                for we in dup.workoutExercises ?? [] { we.exercise = keep }
                for item in dup.routineItems ?? [] { item.exercise = keep }
                for r in dup.records ?? [] { r.exercise = keep }
                if keep.cues.isEmpty { keep.cues = dup.cues }
                if keep.notes.isEmpty { keep.notes = dup.notes }
                context.delete(dup)
            }
            Records.rebuild(keep, context: context)
            merged = true
        }
        if merged { context.saveOrReport() }
    }

    /// Logged exercises from before #72 get their snapshot from the exercise as it is now.
    public static func backfillSnapshots(_ context: ModelContext) {
        let d = FetchDescriptor<WorkoutExercise>(predicate: #Predicate { $0.exerciseName == "" })
        for we in (try? context.fetch(d)) ?? [] where we.exercise != nil { we.snapshotExercise() }
    }

    /// Runs `run` after each import from iCloud, a moment after it lands.
    @MainActor
    public static func runAfterSyncs(_ container: ModelContainer) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: .NSPersistentStoreRemoteChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                pending?.cancel()
                pending = Task { @MainActor in
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    run(container.mainContext)
                }
            }
        }
    }

    @MainActor private static var pending: Task<Void, Never>?
}

/// Personal records rebuilt from history: one per kind per workout, whenever that workout beat
/// everything before it. Used after an import or a merge, when history arrives out of order.
public enum Records {
    public static func rebuild(_ ex: Exercise, context: ModelContext) {
        for r in ex.records ?? [] { context.delete(r) }
        let sessions = (ex.workoutExercises ?? [])
            .filter { $0.workout?.endedAt != nil }
            .sorted { ($0.workout?.startedAt ?? .distantPast) < ($1.workout?.startedAt ?? .distantPast) }
        var best: [PRKind: Double] = [:]
        for we in sessions {
            let sets = we.completedSets.filter { $0.kind.counts && $0.hasAmount }
            let kinds: [PRKind] = we.tracking == .distance ? [.weight, .distance] : [.e1RM, .weight]
            for kind in kinds {
                let value: (SetEntry) -> Double = { $0.value(for: kind) }
                guard let top = sets.max(by: { value($0) < value($1) }) else { continue }
                if value(top) > 0, value(top) > (best[kind] ?? 0) + 0.001 {
                    best[kind] = value(top)
                    context.insert(PersonalRecord(exercise: ex, set: top, kind: kind, value: value(top)))
                }
            }
        }
    }
}
