import Foundation
import SwiftData
import Testing
import LiftLogKit

@Suite("Program sharing", .serialized)
struct ProgramSharingTests {
    private func makeContext() throws -> ModelContext {
        ModelContext(try LiftLogStore.container(cloud: false, inMemory: true))
    }

    private func buildSampleProgram(in ctx: ModelContext) -> Program {
        let bench = Exercise(name: "Bench Press", equipment: .barbell, primary: ["Chest"], secondary: ["Triceps", "Shoulders"], barWeight: 45, rest: 180)
        bench.notes = "Keep shoulder blades tucked"
        bench.cues = "Touch sternum"

        let splitSquat = Exercise(name: "Bulgarian Split Squat", equipment: .dumbbell, primary: ["Quads"], secondary: ["Glutes"], rest: 90, isCustom: true, unilateral: true)
        splitSquat.sideRestSeconds = 30

        let suitcase = Exercise(name: "Suitcase Carry", equipment: .kettlebell, primary: ["Abs"], secondary: ["Forearms"], rest: 75, isCustom: true, singleBell: true, tracking: .distance)

        let hack = Exercise(name: "Pendulum Squat", equipment: .machine, primary: ["Quads"], rest: 150, isCustom: true, plateLoaded: true)

        [bench, splitSquat, suitcase, hack].forEach(ctx.insert)

        let upper = Routine(name: "Upper A")
        upper.notes = "Private routine note"
        ctx.insert(upper)
        let bItem = upper.insert(bench, in: ctx)
        bItem.targetSets = 4; bItem.repLow = 5; bItem.repHigh = 5; bItem.targetRPE = 8.5; bItem.restSeconds = 180

        let lower = Routine(name: "Lower A")
        ctx.insert(lower)
        let hItem = lower.insert(hack, in: ctx)
        hItem.targetSets = 3; hItem.repLow = 8; hItem.repHigh = 10
        let ssItem = lower.insert(splitSquat, in: ctx)
        ssItem.targetSets = 3; ssItem.repLow = 10; ssItem.repHigh = 12
        let cItem = lower.insert(suitcase, in: ctx)
        cItem.targetSets = 3
        lower.toggleSuperset(ssItem) // superset split squat + suitcase carry

        // 6 slots where Upper A is reused twice + 2 rest days.
        let p = Program.make(named: "Upper / Lower + Carry", in: ctx)
        p.add(upper, in: ctx)
        p.add(lower, in: ctx)
        p.addRest(in: ctx)
        p.add(upper, in: ctx)
        p.add(lower, in: ctx)
        p.addRest(in: ctx)
        p.activate(in: ctx)
        try? ctx.save()
        return p
    }

    @Test func roundTripsThroughBothMessageURLAndLiftLogFile() throws {
        let sender = try makeContext()
        let program = buildSampleProgram(in: sender)

        let shared = SharedProgram(program: program)
        #expect(shared.version == 1)
        #expect(shared.summaryLine == "6 slots · 4 workouts, 2 rest days")
        #expect(shared.routines.count == 2, "reused routines are deduplicated in payload")
        #expect(shared.exercises.count == 4)
        #expect(shared.totalPlannedSets == 26)

        // Message URL stays well under iMessage's ~5 KB URL query ceiling.
        let msgURL = try shared.messageURL()
        #expect(msgURL.absoluteString.utf8.count < 1500)
        let fromMessage = try SharedProgram.decode(from: msgURL)
        #expect(fromMessage == shared)

        // App handoff URL (`liftlog://program?p=...`) decodes identically.
        let appURL = try shared.appImportURL()
        #expect(appURL.scheme == "liftlog")
        #expect(try SharedProgram.decode(from: appURL) == shared)

        // `.liftlog` temporary file writes readable JSON and decodes identically.
        let fileURL = try shared.writeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: fileURL) }
        #expect(fileURL.pathExtension == "liftlog")
        let rawText = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(!rawText.contains("Touch sternum"), "personal cues never leak")
        #expect(!rawText.contains("Private routine note"), "personal routine notes never leak")
        #expect(try SharedProgram.decode(from: fileURL) == shared)
    }

    @Test func importsInactiveMatchesExistingExercisesAndPreservesCustomMechanics() throws {
        let sender = try makeContext()
        let sourceProgram = buildSampleProgram(in: sender)
        let payload = try SharedProgram.decode(from: try SharedProgram(program: sourceProgram).messageURL())

        // Recipient already has an active program, a routine also named "Upper A", and Bench Press.
        let recipient = try makeContext()
        let existingBench = Exercise(name: "bench press", equipment: .barbell, primary: ["Chest"], barWeight: 45)
        existingBench.cues = "Recipient's own cue"
        recipient.insert(existingBench)

        let existingRoutine = Routine(name: "Upper A")
        recipient.insert(existingRoutine)
        existingRoutine.insert(existingBench, in: recipient).targetSets = 1

        let activeProgram = Program.make(named: "My Current Split", in: recipient)
        activeProgram.add(existingRoutine, in: recipient)
        activeProgram.activate(in: recipient)
        try recipient.save()

        #expect(payload.newExerciseNames(in: recipient) == ["Pendulum Squat", "Bulgarian Split Squat", "Suitcase Carry"])
        #expect(payload.matchesExistingProgram(in: recipient) == false)

        let result = try payload.importInto(recipient)
        #expect(result.program.isActive == false, "imported program never disturbs active cycle")
        #expect(activeProgram.isActive == true)
        #expect(result.newExercises == ["Pendulum Squat", "Bulgarian Split Squat", "Suitcase Carry"])

        // Existing Bench Press matched case-insensitively with recipient's cues untouched.
        let allBench = try recipient.fetch(FetchDescriptor<Exercise>()).filter { $0.name.lowercased() == "bench press" }
        #expect(allBench.count == 1)
        #expect(allBench.first?.cues == "Recipient's own cue")

        // Recipient's existing "Upper A" routine was NOT mutated; imported program got its own copy.
        #expect(existingRoutine.orderedItems.first?.targetSets == 1)
        let importedUpper = try #require(result.program.cycle[0].routine)
        #expect(importedUpper !== existingRoutine)
        #expect(importedUpper === result.program.cycle[3].routine, "slots sharing a routine still share it after import")
        #expect(importedUpper.orderedItems.first?.targetSets == 4)
        #expect(importedUpper.orderedItems.first?.targetRPE == 8.5)

        // Custom exercise mechanical flags survived intact.
        let importedLower = try #require(result.program.cycle[1].routine)
        #expect(importedLower.blocks.map(\.count) == [1, 2], "superset survived")
        let carry = try #require(importedLower.orderedItems[2].exercise)
        #expect(carry.isCustom && carry.tracking == .distance && carry.singleBell && carry.equipment == .kettlebell)
        let split = try #require(importedLower.orderedItems[1].exercise)
        #expect(split.unilateral && split.sideRestSeconds == 30)
        let pendulum = try #require(importedLower.orderedItems[0].exercise)
        #expect(pendulum.plateLoaded && pendulum.defaultRestSeconds == 150)

        // Re-opening the same payload detects the duplicate and can import a named copy.
        #expect(payload.matchesExistingProgram(in: recipient) == true)
        let second = try payload.importInto(recipient, asCopy: true)
        #expect(second.program.name == "Upper / Lower + Carry copy")
        #expect(second.program.isActive == false)
        #expect(second.newExercises.isEmpty)
    }

    @Test func rejectsEmptyCorruptAndFutureVersionPayloads() throws {
        let ctx = try makeContext()
        let empty = Program.make(named: "Empty", in: ctx)
        empty.addRest(in: ctx)
        #expect(!empty.canShare)
        #expect(throws: SharedProgram.ShareError.emptyProgram) {
            _ = try SharedProgram(program: empty).messageURL()
        }

        let futureJSON = Data(#"{"version":99,"name":"Future","slots":[],"routines":[],"exercises":[]}"#.utf8)
        #expect(throws: SharedProgram.ShareError.newerVersion(99)) {
            _ = try SharedProgram.decode(fileData: futureJSON)
        }

        #expect(throws: SharedProgram.ShareError.unreadable) {
            _ = try SharedProgram.decode(token: "not-valid-zlib")
        }

        // Oversized token (>16 KB) is rejected before decompression.
        let hugeToken = String(repeating: "A", count: 20_000)
        #expect(throws: SharedProgram.ShareError.unreadable) {
            _ = try SharedProgram.decode(token: hugeToken)
        }

        // Oversized file (>512 KB) is rejected before JSON parsing.
        let hugeData = Data(repeating: 0x20, count: 600_000)
        #expect(throws: SharedProgram.ShareError.unreadable) {
            _ = try SharedProgram.decode(fileData: hugeData)
        }
    }

    @Test func matchesRenamedBuiltInExercisesAndSurvivesMidMergeSync() throws {
        let sender = try makeContext()
        let senderBench = Exercise(name: "Bench Press", equipment: .barbell, primary: ["Chest"], barWeight: 45)
        senderBench.seedKey = "bench-press"
        sender.insert(senderBench)
        let push = Routine(name: "Push")
        sender.insert(push)
        push.insert(senderBench, in: sender).targetSets = 4
        let source = Program.make(named: "Bench Spec", in: sender)
        source.add(push, in: sender)
        let payload = try SharedProgram.decode(from: try SharedProgram(program: source).messageURL())

        // Recipient renamed their built-in Bench Press AND has a duplicate built-in from an
        // in-flight iCloud sync merge before `StoreMaintenance.mergeDuplicateBuiltIns` ran.
        let recipient = try makeContext()
        let keepBench = Exercise(name: "Flat Barbell Bench", equipment: .barbell, primary: ["Chest"], barWeight: 20)
        keepBench.seedKey = "bench-press"
        keepBench.createdAt = Date(timeIntervalSince1970: 1_700_000_000)
        keepBench.cues = "Leg drive"
        keepBench.unitRaw = WeightUnit.kg.rawValue

        let syncDupBench = Exercise(name: "Bench Press", equipment: .barbell, primary: ["Chest"], barWeight: 20)
        syncDupBench.seedKey = "bench-press"
        syncDupBench.createdAt = Date(timeIntervalSince1970: 1_750_000_000)
        syncDupBench.unitRaw = WeightUnit.kg.rawValue

        UnitSync.choose(.kg, in: recipient)
        recipient.insert(keepBench)
        recipient.insert(syncDupBench)
        try recipient.save()

        #expect(payload.newExerciseNames(in: recipient).isEmpty, "renamed built-in still matches via seedKey")

        let imported = try payload.importInto(recipient)
        #expect(imported.newExercises.isEmpty)
        let linked = try #require(imported.program.cycle.first?.routine?.orderedItems.first?.exercise)
        #expect(linked === keepBench, "attaches to the canonical oldest built-in even mid-merge")

        // After iCloud sync finishes and StoreMaintenance merges duplicates, the imported routine stays intact.
        StoreMaintenance.run(recipient)
        let remainingExercises = try recipient.fetch(FetchDescriptor<Exercise>())
        #expect(remainingExercises.count == 1)
        #expect(remainingExercises.first?.name == "Flat Barbell Bench")
        #expect(imported.program.cycle.first?.routine?.orderedItems.first?.exercise === keepBench)
        #expect(payload.matchesExistingProgram(in: recipient) == true)
    }

    @Test func matchesByStableIDBeforeNameAndCreatesUnknownExercisesAsCopies() throws {
        // Sender: a custom exercise that this recipient already has (same uid, renamed here),
        // and one the recipient has never seen.
        let sender = try makeContext()
        let sled = Exercise(name: "Sled Push", equipment: .other, primary: ["Quads"], isCustom: true)
        let carry = Exercise(name: "Suitcase Carry", equipment: .dumbbell, primary: ["Core"], isCustom: true)
        sender.insert(sled)
        sender.insert(carry)
        let day = Routine(name: "Conditioning")
        sender.insert(day)
        day.insert(sled, in: sender)
        day.insert(carry, in: sender)
        let source = Program.make(named: "Engine", in: sender)
        source.add(day, in: sender)
        let payload = try SharedProgram.decode(token: try SharedProgram(program: source).encodedToken())
        #expect(payload.exercises.map(\.uid) == [sled.uid, carry.uid], "uids survive the token round trip")

        let recipient = try makeContext()
        let mine = Exercise(name: "Prowler", equipment: .other, primary: ["Quads"], isCustom: true)
        mine.uid = sled.uid
        mine.cues = "Low hips"
        recipient.insert(mine)
        try recipient.save()

        #expect(payload.newExerciseNames(in: recipient) == ["Suitcase Carry"])
        let first = try payload.importInto(recipient)
        #expect(first.newExercises == ["Suitcase Carry"])
        let items = try #require(first.program.cycle.first?.routine?.orderedItems)
        #expect(items.first?.exercise === mine, "matched by uid despite the rename")
        #expect(mine.name == "Prowler" && mine.cues == "Low hips", "a match is never overwritten")
        #expect(items.last?.exercise?.isCustom == true)
        #expect(first.program.isActive == false)

        // A second import is a separate copy and reuses the exercise it created the first time.
        let second = try payload.importInto(recipient, asCopy: true)
        #expect(second.newExercises.isEmpty)
        #expect(second.program !== first.program)
        #expect(second.program.name == "Engine copy")
        let programs = try recipient.fetch(FetchDescriptor<Program>())
        #expect(programs.count == 2)
        let exercises = try recipient.fetch(FetchDescriptor<Exercise>())
        #expect(exercises.count == 2)
    }

    @Test func appGroupSnapshotBridgeSyncsActiveFirstAndConsumesPendingImports() throws {
        let ctx = try makeContext()
        let p1 = buildSampleProgram(in: ctx) // active
        let r = Routine(name: "Quick")
        ctx.insert(r)
        r.insert(try #require(try ctx.fetch(FetchDescriptor<Exercise>()).first), in: ctx)
        let p2 = Program.make(named: "Backup Plan", in: ctx)
        p2.add(r, in: ctx)
        try ctx.save()

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("liftlog-group-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        ProgramSnapshotStore.sync(from: ctx, directory: dir)
        let loaded = ProgramSnapshotStore.loadSnapshots(directory: dir)
        #expect(loaded.count == 2)
        #expect(loaded[0].isActive == true && loaded[0].program.name == p1.name)
        #expect(loaded[1].isActive == false && loaded[1].program.name == "Backup Plan")

        ProgramSnapshotStore.savePendingImport(loaded[0].program, directory: dir)
        #expect(ProgramSnapshotStore.consumePendingImport(directory: dir) == loaded[0].program)
        #expect(ProgramSnapshotStore.consumePendingImport(directory: dir) == nil, "consumed once")
    }
}
