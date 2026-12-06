import Foundation
import SwiftData
import Testing
import LiftLogKit

/// Programs count sets per muscle, warn about overlap and exclude muscles while they heal, so
/// every exercise needs a muscle from the one shared list.
@Suite("Muscle tags", .serialized)
struct MuscleTagTests {
    private func seeded() throws -> ModelContext {
        let ctx = ModelContext(try LiftLogStore.container(cloud: false, inMemory: true))
        UserDefaults.standard.removeObject(forKey: "seedVersion")
        SeedData.seedIfNeeded(ctx)
        return ctx
    }

    @Test func everySeededExerciseHasAKnownMainMuscle() throws {
        let all = try seeded().fetch(FetchDescriptor<Exercise>())
        #expect(all.count > 40)
        for e in all {
            #expect(!e.primaryMuscles.isEmpty, "\(e.name) has no muscle")
            #expect(e.primaryMuscles.allSatisfy { Muscles.all.contains($0) && $0 != "Other" },
                    "\(e.name) is tagged \(e.primaryMuscles)")
            #expect(e.secondaryMuscles.allSatisfy { Muscles.all.contains($0) && $0 != "Other" },
                    "\(e.name) has secondary \(e.secondaryMuscles)")
        }
    }

    @Test(arguments: [
        ("Seesaw DB Press", "Shoulders"), ("Lat Pulldown Underhand", "Back"), ("Incline DB Press", "Chest"),
        ("Romanian Deadlift DB", "Hamstrings"), ("Leg Press", "Quads"), ("Close-Grip Bench Press", "Chest"),
        ("Cable Crunch", "Abs"), ("Hip Thrust Machine", "Glutes"), ("Spider Curl", "Biceps"),
        ("Zercher Squat", "Quads"), ("Mystery Move", "Other"),
    ])
    func guessesAMuscleFromTheName(name: String, muscle: String) {
        #expect(Muscles.guess(name) == muscle)
    }

    @Test func olderTagsMapOntoTheList() {
        #expect(Muscles.normalized("Core") == "Abs")
        #expect(Muscles.normalized("Full Body") == "Other")
        #expect(Muscles.normalized("quads") == "Quads")
        #expect(Muscles.normalized("Lats") == "Back")
    }

    @Test func retagFillsOtherFromTheNameAndLeavesChoicesAlone() throws {
        let ctx = try seeded()
        let untagged = Exercise(name: "Seesaw DB Press", equipment: .dumbbell, primary: ["Other"], isCustom: true)
        let picked = Exercise(name: "Landmine Press", equipment: .barbell, primary: ["Chest"], isCustom: true)
        let macTag = Exercise(name: "Pallof Hold", equipment: .cable, primary: ["Core"], isCustom: true)
        let unknown = Exercise(name: "Ben", equipment: .barbell, primary: ["Other"], isCustom: true)
        [untagged, picked, macTag, unknown].forEach(ctx.insert)
        SeedData.retagMuscles(ctx)
        #expect(untagged.primaryMuscles == ["Shoulders"])
        #expect(picked.primaryMuscles == ["Chest"], "a muscle picked by hand stays")
        #expect(macTag.primaryMuscles == ["Abs"])
        #expect(unknown.primaryMuscles == ["Other"], "no guess: left for the user to tag")
    }
}
