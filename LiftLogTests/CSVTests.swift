import Foundation
import SwiftData
import Testing
@testable import LiftLog

@Suite("Strong and Hevy import, CSV export", .serialized)
struct CSVTests {
    let strong = """
    Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
    2026-11-01 10:00:00,Push,1h 5m,Bench Press (Barbell),W,95,10,0,0,,,
    2026-11-01 10:00:00,Push,1h 5m,Bench Press (Barbell),1,185,5,0,0,,,8
    2026-11-01 10:00:00,Push,1h 5m,Bench Press (Barbell),Rest Timer,0,0,0,120,,,
    2026-11-01 10:00:00,Push,1h 5m,Plank,1,0,0,0,60,,,
    2026-11-01 10:00:00,Push,1h 5m,Farmers Walk,1,70,0,0.04,0,,,
    2026-11-01 10:00:00,Push,1h 5m,Running (Treadmill),1,0,0,2.5,900,,,
    2026-11-01 10:00:00,Push,1h 5m,Kettlebell Swing (Kettlebell),1,53,15,0,0,,,
    """

    let hevy = """
    "title","start_time","end_time","description","exercise_title","superset_id","exercise_notes","set_index","set_type","weight_lbs","reps","distance_miles","duration_seconds","rpe"
    "Pull","8 Nov 2026, 09:00","8 Nov 2026, 09:40","","Lat Pulldown (Cable)","0","","0","warmup","70","12","","",""
    "Pull","8 Nov 2026, 09:00","8 Nov 2026, 09:40","","Lat Pulldown (Cable)","0","","1","normal","120","10","","","8.5"
    "Pull","8 Nov 2026, 09:00","8 Nov 2026, 09:40","","Face Pull (Cable)","0","","0","failure","40","15","","",""
    "Pull","8 Nov 2026, 09:00","8 Nov 2026, 09:40","","Suitcase Carry (Dumbbell)","","","0","normal","60","","0.0284","",""
    """

    @Test func parsesStrongAndSkipsTimersPlanksAndCardio() throws {
        let p = try CSVImport.parse(Data(strong.utf8))
        #expect(p.source == .strong)
        #expect(p.workouts.count == 1)
        #expect(p.skippedRows == 2, "plank and treadmill")
        let ex = try #require(p.workouts.first?.exercises)
        #expect(ex.map(\.name) == ["Bench Press (Barbell)", "Farmers Walk", "Kettlebell Swing (Kettlebell)"])
        #expect(ex[0].sets.map(\.kind) == [.warmup, .working])
        #expect(ex[0].sets[1].rpe == 8)
        #expect(ex[1].isDistance)
        #expect(p.workouts[0].end.timeIntervalSince(p.workouts[0].start) == 3900)
    }

    @Test func parsesHevySupersetsTypesAndCarries() throws {
        let p = try CSVImport.parse(Data(hevy.utf8))
        #expect(p.source == .hevy)
        #expect(p.fileUnit == .lb)
        let ex = try #require(p.workouts.first?.exercises)
        #expect(ex.count == 3)
        #expect(ex[0].superset == "0" && ex[1].superset == "0")
        #expect(ex[0].sets.first?.kind == .warmup)
        #expect(ex[1].sets.first?.kind == .failure)
        #expect(ex[2].isDistance)
    }

    @Test func rejectsFilesThatArentExports() {
        #expect(throws: CSVImport.ImportError.self) { try CSVImport.parse(Data("a,b,c\n1,2,3".utf8)) }
    }

    @Test func handlesQuotedFieldsAndSemicolons() {
        let rows = CSVImport.rows("a;\"b;c\";\"say \"\"hi\"\"\"\n1;2;3", delimiter: ";")
        #expect(rows == [["a", "b;c", "say \"hi\""], ["1", "2", "3"]])
    }

    @Test func splitsEquipmentFromNames() {
        #expect(CSVImport.split("Bench Press (Barbell)").equipment == .barbell)
        #expect(CSVImport.split("Swing (Kettlebell)").equipment == .kettlebell)
        #expect(CSVImport.split("Row (Dumbbell)").base == "Row")
        #expect(CSVImport.split("Plank").equipment == nil)
    }

    @Test func importMatchesLibraryConvertsCarriesAndRebuildsPRs() throws {
        let ctx = try TestStore.context()
        TestStore.exercise("Bench Press", .barbell, in: ctx, bar: 45)
        let p = try CSVImport.parse(Data(strong.utf8))
        let r = Importer.apply(p, fileUnit: .lb, into: ctx)
        #expect(r.workouts == 1)
        #expect(r.sets == 4)
        #expect(r.newExercises == 2, "Farmers Walk and Kettlebell Swing aren't in this library")

        let all = try ctx.fetch(FetchDescriptor<Exercise>())
        let walk = try #require(all.first { $0.name == "Farmers Walk" })
        #expect(walk.tracking == .distance)
        let carrySet = try #require(walk.workoutExercises?.first?.orderedSets.first)
        // 0.04 miles ≈ 70 yd
        #expect(abs(carrySet.distance - 70) <= 1)
        // Regression: PRs must be rebuilt for exercises the import itself created.
        #expect(walk.best(.weight)?.value == 70)
        #expect(walk.best(.distance) != nil)
        let swing = try #require(all.first { $0.name == "Kettlebell Swing (Kettlebell)" })
        #expect(swing.equipment == .kettlebell)
        #expect(swing.best(.e1RM) != nil)
    }

    @Test func reimportingTheSameFileAddsNothing() throws {
        let ctx = try TestStore.context()
        let p = try CSVImport.parse(Data(hevy.utf8))
        _ = Importer.apply(p, fileUnit: .lb, into: ctx)
        let again = Importer.apply(p, fileUnit: .lb, into: ctx)
        #expect(again.workouts == 0)
        #expect(again.duplicates == 1)
    }

    @Test func convertsKgFilesToPounds() throws {
        let ctx = try TestStore.context()
        let kg = """
        Date,Workout Name,Duration,Exercise Name,Set Order,Weight,Reps,Distance,Seconds,Notes,Workout Notes,RPE
        2026-11-02 10:00:00,Legs,45m,Squat (Barbell),1,100,5,0,0,,,
        """
        let p = try CSVImport.parse(Data(kg.utf8))
        _ = Importer.apply(p, fileUnit: .kg, into: ctx)
        let set = try #require(try ctx.fetch(FetchDescriptor<SetEntry>()).first)
        #expect(abs(set.weight - 220.5) < 0.3)
    }

    @Test func exportUsesStrongLayoutAndPairsShareASetNumber() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Split Squat", .dumbbell, in: ctx, unilateral: true)
        let w = Workout(name: "Legs")
        w.endedAt = w.startedAt.addingTimeInterval(1800)
        ctx.insert(w)
        let we = WorkoutExercise(exercise: ex, order: 0)
        we.workout = w
        ctx.insert(we)
        for (i, side) in [Side.left, .right].enumerated() {
            let s = SetEntry(index: i, weight: 40, reps: 10)
            s.side = side
            s.completedAt = Date()
            s.workoutExercise = we
            ctx.insert(s)
        }
        try ctx.save()
        let lines = Exporter.csv(ctx).split(separator: "\n")
        #expect(lines.first?.hasPrefix("Date,Workout Name,Duration,Exercise Name,Set Order") == true)
        let orders = lines.dropFirst().map { $0.split(separator: ",", omittingEmptySubsequences: false)[4] }
        #expect(orders == ["1", "1"])
    }

    @Test func exportedCarriesImportBackToTheSameDistance() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Farmer's Carry", .dumbbell, in: ctx, tracking: .distance)
        let w = Workout(name: "Carry")
        w.endedAt = w.startedAt.addingTimeInterval(600)
        ctx.insert(w)
        let we = WorkoutExercise(exercise: ex, order: 0)
        we.workout = w
        ctx.insert(we)
        let s = SetEntry(index: 0, weight: 70, distance: 40)
        s.completedAt = Date()
        s.workoutExercise = we
        ctx.insert(s)
        try ctx.save()

        let csv = Exporter.csv(ctx)
        let fresh = try TestStore.context()
        TestStore.exercise("Farmer's Carry", .dumbbell, in: fresh, tracking: .distance)
        _ = Importer.apply(try CSVImport.parse(Data(csv.utf8)), fileUnit: .lb, into: fresh)
        let back = try #require(try fresh.fetch(FetchDescriptor<SetEntry>()).first)
        #expect(back.distance == 40)
        #expect(back.weight == 70)
    }
}
