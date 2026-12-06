import Foundation
import SwiftData
import Testing
import LiftLogKit

/// App Clip → full app handoff (#97): one shared routine plus the workout logged with it.
@Suite("App Clip handoff", .serialized)
struct ClipHandoffTests {
    private func makeContext() throws -> ModelContext {
        ModelContext(try LiftLogStore.container(cloud: false, inMemory: true))
    }

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The sender's routine: a barbell lift and a unilateral dumbbell lift.
    private func sharedRoutine() throws -> SharedProgram {
        let ctx = try makeContext()
        let bench = Exercise(name: "Bench Press", equipment: .barbell, primary: ["Chest"], barWeight: 45, rest: 180)
        bench.seedKey = "bench-press"
        let split = Exercise(name: "Bulgarian Split Squat", equipment: .dumbbell, primary: ["Quads"], rest: 90,
                             isCustom: true, unilateral: true)
        [bench, split].forEach(ctx.insert)
        let r = Routine(name: "Push A")
        ctx.insert(r)
        let b = r.insert(bench, in: ctx)
        b.targetSets = 3; b.repLow = 5; b.repHigh = 5; b.restSeconds = 150
        r.insert(split, in: ctx).targetSets = 2
        return SharedProgram(routine: r)
    }

    /// What the clip does: import the routine, log a workout, pack the handoff.
    private func clipHandoff(_ shared: SharedProgram) throws -> ClipHandoff {
        let clip = try makeContext()
        let (routine, exercises) = try shared.importRoutine(at: 0, into: clip)
        let w = Workout(name: routine.name, routine: routine)
        w.startedAt = Date(timeIntervalSince1970: 1_800_000_000)
        w.endedAt = w.startedAt.addingTimeInterval(1800)
        clip.insert(w)
        for (i, item) in routine.orderedItems.enumerated() {
            let we = WorkoutExercise(exercise: item.exercise!, order: i)
            we.workout = w
            clip.insert(we)
            for n in 0..<2 {
                let s = SetEntry(index: n, weight: 100 + Double(n) * 10, reps: 5, rpe: n == 1 ? 8 : nil)
                s.completedAt = w.startedAt.addingTimeInterval(Double(i * 300 + n * 120))
                s.workoutExercise = we
                clip.insert(s)
            }
            // An unticked set never travels.
            let open = SetEntry(index: 2, weight: 120, reps: 5)
            open.workoutExercise = we
            clip.insert(open)
        }
        let byID = Dictionary(uniqueKeysWithValues: exercises.map { ($0.value.persistentModelID, $0.key) })
        let logged = ClipHandoff.LoggedWorkout(workout: w) { byID[$0.persistentModelID] }
        return ClipHandoff(routine: shared, workout: logged)
    }

    @Test func singleRoutineShareIsOneSlot() throws {
        let shared = try sharedRoutine()
        #expect(shared.isSingleRoutine)
        #expect(shared.slots == [SharedProgram.Slot(routine: 0)])
        #expect(shared.displayName == "Push A")
        let url = try shared.messageURL()
        #expect(url.host == SharedProgram.linkDomain)
        #expect(url.path == "/r")
        #expect(try SharedProgram.decode(from: url) == shared)
    }

    @Test func oldGitHubLinksStillDecode() throws {
        let shared = try sharedRoutine()
        let token = try shared.encodedToken()
        let old = try #require(URL(string: "https://github.com/SaiNissankula/LiftLog?p=\(token)"))
        #expect(try SharedProgram.decode(from: old) == shared)
    }

    @Test func handoffRoundTripsThroughJSON() throws {
        let handoff = try clipHandoff(try sharedRoutine())
        let data = try JSONEncoder().encode(handoff)
        #expect(try JSONDecoder().decode(ClipHandoff.self, from: data) == handoff)
        let w = try #require(handoff.workout)
        #expect(w.exercises.count == 2)
        #expect(w.exercises.allSatisfy { $0.sets.count == 2 }, "only ticked sets travel")
        #expect(w.exercises[0].sets[1].rpe == 8)
    }

    @Test func storeAppendsReplacesAndClears() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let shared = try sharedRoutine()
        // Workout started: the routine alone. Saving it again changes nothing.
        let started = ClipHandoff(routine: shared)
        ClipHandoffStore.save(started, directory: dir)
        ClipHandoffStore.save(started, directory: dir)
        #expect(ClipHandoffStore.load(directory: dir) == [started])
        // Workout saved: replaces the routine-only entry.
        var finished = started
        finished.workout = try clipHandoff(shared).workout
        ClipHandoffStore.save(finished, directory: dir)
        #expect(ClipHandoffStore.load(directory: dir) == [finished])
        // The same routine again, a second workout: both stay.
        ClipHandoffStore.save(started, directory: dir)
        var second = started
        second.workout = try clipHandoff(shared).workout
        second.workout?.uid = UUID().uuidString
        ClipHandoffStore.save(second, directory: dir)
        #expect(ClipHandoffStore.load(directory: dir) == [finished, second])
        // Another routine is its own entry.
        ClipHandoffStore.save(ClipHandoff(routine: shared), directory: dir)
        #expect(ClipHandoffStore.load(directory: dir).count == 3)
        ClipHandoffStore.clear(directory: dir)
        #expect(ClipHandoffStore.load(directory: dir).isEmpty)
    }

    @Test func twoWorkoutsOfOneRoutineMakeOneRoutine() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let shared = try sharedRoutine()
        var a = try clipHandoff(shared)
        var b = try clipHandoff(shared)
        b.routineUID = a.routineUID
        a.workout?.uid = UUID().uuidString
        ClipHandoffStore.save(a, directory: dir)
        ClipHandoffStore.save(b, directory: dir)
        let app = try makeContext()
        let results = ClipHandoffStore.importAll(into: app, directory: dir)
        #expect(results.count == 2)
        #expect(try app.fetchCount(FetchDescriptor<Routine>()) == 1)
        #expect(try app.fetchCount(FetchDescriptor<Workout>()) == 2)
    }

    @Test func importsRoutineAndWorkoutMatchingTheLibrary() throws {
        let handoff = try clipHandoff(try sharedRoutine())
        let app = try makeContext()
        // The full app already has bench press (a built-in, matched by seedKey despite the rename).
        let bench = Exercise(name: "Flat Bench", equipment: .barbell, primary: ["Chest"], barWeight: 45)
        bench.seedKey = "bench-press"
        app.insert(bench)
        try app.save()

        let result = try handoff.importInto(app)
        #expect(result.routine.uid == handoff.routineUID)
        #expect(result.routine.name == "Push A")
        #expect(result.routine.orderedItems.map(\.targetSets) == [3, 2])
        #expect(result.routine.orderedItems.first?.exercise === bench)

        let w = try #require(result.workout)
        #expect(w.uid == handoff.workout?.uid)
        #expect(w.routine === result.routine)
        #expect(w.endedAt != nil)
        #expect(w.ordered.count == 2)
        #expect(w.ordered[0].exercise === bench)
        #expect(w.ordered[0].completedSetCount == 2)
        #expect(w.ordered[0].exerciseName == "Flat Bench", "history snapshots the app's exercise")
        #expect(w.volume > 0)

        let exercises = try app.fetch(FetchDescriptor<Exercise>())
        #expect(exercises.count == 2, "bench matched, the split squat created once")
        #expect(exercises.contains { $0.name == "Bulgarian Split Squat" && $0.isCustom && $0.unilateral })
    }

    @Test func secondImportAddsNothing() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let handoff = try clipHandoff(try sharedRoutine())
        let app = try makeContext()

        ClipHandoffStore.save(handoff, directory: dir)
        let first = ClipHandoffStore.importAll(into: app, directory: dir)
        #expect(first.count == 1)
        #expect(first.first?.workout != nil)
        #expect(ClipHandoffStore.load(directory: dir).isEmpty, "the file is gone after import")

        // Nothing waiting: a second launch imports nothing.
        #expect(ClipHandoffStore.importAll(into: app, directory: dir).isEmpty)

        // Even if the file came back (a failed delete), the same handoff adds no duplicates.
        ClipHandoffStore.save(handoff, directory: dir)
        let again = ClipHandoffStore.importAll(into: app, directory: dir)
        #expect(again.first?.workout == nil)
        #expect(try app.fetchCount(FetchDescriptor<Routine>()) == 1)
        #expect(try app.fetchCount(FetchDescriptor<Workout>()) == 1)
        #expect(try app.fetchCount(FetchDescriptor<Exercise>()) == 2)
        #expect(try app.fetchCount(FetchDescriptor<SetEntry>()) == 4)
    }

    @Test func routineWithoutWorkoutStillComesOver() throws {
        let app = try makeContext()
        let result = try ClipHandoff(routine: try sharedRoutine()).importInto(app)
        #expect(result.workout == nil)
        #expect(try app.fetchCount(FetchDescriptor<Routine>()) == 1)
        #expect(try app.fetchCount(FetchDescriptor<Program>()) == 0, "a routine, not a one-slot program")
    }

    @Test func rejectsNewerOrBrokenHandoffs() throws {
        let app = try makeContext()
        var newer = ClipHandoff(routine: try sharedRoutine())
        newer.version = ClipHandoff.currentVersion + 1
        #expect(throws: ClipHandoff.HandoffError.newerVersion(newer.version)) { try newer.importInto(app) }
        let empty = ClipHandoff(routine: SharedProgram(name: "x", slots: [], routines: [], exercises: []))
        #expect(throws: ClipHandoff.HandoffError.unreadable) { try empty.importInto(app) }
    }
}
