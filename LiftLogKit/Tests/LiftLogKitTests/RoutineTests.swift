import Foundation
import SwiftData
import Testing
import LiftLogKit

/// Routines are what the Mac builds and the phone runs, so these cover the shared rules.
@Suite("Routines", .serialized)
struct RoutineTests {
    final class Store {
        let container: ModelContainer
        let context: ModelContext
        init() throws {
            container = try LiftLogStore.container(cloud: false, inMemory: true)
            context = ModelContext(container)
        }
        func exercise(_ name: String, _ eq: Equipment = .barbell) -> Exercise {
            let e = Exercise(name: name, equipment: eq, primary: ["Chest"])
            context.insert(e)
            return e
        }
    }

    private func names(_ r: Routine) -> [String] { r.orderedItems.map { $0.exercise?.name ?? "?" } }

    @Test func savedRoutineLoadsBackFromAFreshContext() throws {
        let store = try Store()
        let bench = store.exercise("Bench"), row = store.exercise("Row"), curl = store.exercise("Curl", .dumbbell)
        let r = Routine(name: "Upper A")
        r.notes = "Heavy day"
        store.context.insert(r)
        let b = r.insert(bench, in: store.context)
        b.targetSets = 5; b.repLow = 3; b.repHigh = 5; b.targetRPE = 8; b.restSeconds = 180
        r.insert(row, in: store.context)
        r.insert(curl, in: store.context)
        r.toggleSuperset(r.orderedItems[1])
        try store.context.save()

        let fresh = ModelContext(store.container)
        let loaded = try #require(try fresh.fetch(FetchDescriptor<Routine>()).first)
        #expect(loaded.name == "Upper A")
        #expect(loaded.notes == "Heavy day")
        #expect(names(loaded) == ["Bench", "Row", "Curl"])
        let first = loaded.orderedItems[0]
        #expect(first.targetSets == 5 && first.repLow == 3 && first.repHigh == 5)
        #expect(first.targetRPE == 8 && first.restSeconds == 180)
        #expect(loaded.orderedItems[1].supersetGroup != nil)
        #expect(loaded.orderedItems[1].supersetGroup == loaded.orderedItems[2].supersetGroup)
        #expect(loaded.blocks.map(\.count) == [1, 2])
    }

    @Test func newItemsTakeTheExerciseRest() throws {
        let store = try Store()
        let squat = store.exercise("Squat")
        squat.defaultRestSeconds = 240
        let r = Routine(name: "Legs")
        store.context.insert(r)
        #expect(r.insert(squat, in: store.context).restSeconds == 240)
    }

    @Test func insertAtAnIndexRenumbers() throws {
        let store = try Store()
        let r = Routine(name: "R")
        store.context.insert(r)
        r.insert(store.exercise("A"), in: store.context)
        r.insert(store.exercise("C"), in: store.context)
        r.insert(store.exercise("B"), at: 1, in: store.context)
        r.insert(store.exercise("Z"), at: 99, in: store.context)
        r.insert(store.exercise("First"), at: -3, in: store.context)
        #expect(names(r) == ["First", "A", "B", "C", "Z"])
        #expect(r.orderedItems.map(\.order) == [0, 1, 2, 3, 4])
    }

    @Test func droppingInsideASupersetJoinsIt() throws {
        let store = try Store()
        let r = Routine(name: "R")
        store.context.insert(r)
        r.insert(store.exercise("A"), in: store.context)
        r.insert(store.exercise("B"), in: store.context)
        r.toggleSuperset(r.orderedItems[0])
        let mid = r.insert(store.exercise("Mid"), at: 1, in: store.context)
        #expect(mid.supersetGroup == r.orderedItems[0].supersetGroup)
        let end = r.insert(store.exercise("End"), in: store.context)
        #expect(end.supersetGroup == nil)
    }

    @Test func moveMatchesSwiftUIOnMove() throws {
        let store = try Store()
        let r = Routine(name: "R")
        store.context.insert(r)
        for n in ["A", "B", "C", "D"] { r.insert(store.exercise(n), in: store.context) }
        r.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)   // A to before D
        #expect(names(r) == ["B", "C", "A", "D"])
        r.move(fromOffsets: IndexSet(integer: 3), toOffset: 0)   // D to the top
        #expect(names(r) == ["D", "B", "C", "A"])
        r.move(fromOffsets: IndexSet([0, 1]), toOffset: 4)       // D, B to the end
        #expect(names(r) == ["C", "A", "D", "B"])
        #expect(r.orderedItems.map(\.order) == [0, 1, 2, 3])
    }

    @Test func movingASupersetApartClearsIt() throws {
        let store = try Store()
        let r = Routine(name: "R")
        store.context.insert(r)
        for n in ["A", "B", "C"] { r.insert(store.exercise(n), in: store.context) }
        r.toggleSuperset(r.orderedItems[0])                      // A+B
        r.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)   // B, C, A
        #expect(r.orderedItems.allSatisfy { $0.supersetGroup == nil })
    }

    @Test func supersetWithNextJoinsAnExistingSuperset() throws {
        let store = try Store()
        let r = Routine(name: "R")
        store.context.insert(r)
        for n in ["A", "B", "C"] { r.insert(store.exercise(n), in: store.context) }
        r.toggleSuperset(r.orderedItems[1])                      // B+C
        r.toggleSuperset(r.orderedItems[0])                      // A joins: A+B+C
        #expect(r.blocks.map(\.count) == [3])
        r.toggleSuperset(r.orderedItems[2])                      // takes the whole superset apart
        #expect(r.blocks.map(\.count) == [1, 1, 1])
    }

    @Test func lastItemCantSupersetAlone() throws {
        let store = try Store()
        let r = Routine(name: "R")
        store.context.insert(r)
        r.insert(store.exercise("A"), in: store.context)
        r.toggleSuperset(r.orderedItems[0])
        #expect(r.orderedItems[0].supersetGroup == nil)
    }

    @Test func removingAPartnerLeavesNoHalfSuperset() throws {
        let store = try Store()
        let r = Routine(name: "R")
        store.context.insert(r)
        for n in ["A", "B", "C"] { r.insert(store.exercise(n), in: store.context) }
        r.toggleSuperset(r.orderedItems[0])
        r.remove(r.orderedItems[1], in: store.context)
        try store.context.save()
        #expect(names(r) == ["A", "C"])
        #expect(r.orderedItems.map(\.order) == [0, 1])
        #expect(r.orderedItems[0].supersetGroup == nil)
        #expect(try store.context.fetchCount(FetchDescriptor<RoutineExercise>()) == 2)
    }

    @Test func deletingARoutineKeepsTheExercises() throws {
        let store = try Store()
        let bench = store.exercise("Bench")
        let r = Routine(name: "R")
        store.context.insert(r)
        r.insert(bench, in: store.context)
        try store.context.save()
        store.context.delete(r)
        try store.context.save()
        #expect(try store.context.fetchCount(FetchDescriptor<RoutineExercise>()) == 0)
        #expect(try store.context.fetchCount(FetchDescriptor<Exercise>()) == 1)
    }

    @Test func duplicateCopiesTargetsAndSupersets() throws {
        let store = try Store()
        let r = Routine(name: "Push")
        store.context.insert(r)
        let a = r.insert(store.exercise("A"), in: store.context)
        a.targetSets = 4; a.repLow = 6; a.repHigh = 8
        r.insert(store.exercise("B"), in: store.context)
        r.toggleSuperset(a)
        let copy = r.duplicate(in: store.context)
        #expect(copy.name == "Push copy")
        #expect(names(copy) == ["A", "B"])
        #expect(copy.orderedItems[0].targetSets == 4 && copy.orderedItems[0].repRangeLabel == "6–8")
        #expect(copy.blocks.map(\.count) == [2])
        #expect(r.orderedItems.count == 2, "the original is untouched")
    }

    @Test func seedLibraryLoadsOnce() throws {
        let store = try Store()
        SeedData.seedIfNeeded(store.context)
        let first = try store.context.fetchCount(FetchDescriptor<Exercise>())
        SeedData.seedIfNeeded(store.context)
        #expect(first > 30)
        #expect(try store.context.fetchCount(FetchDescriptor<Exercise>()) == first)
    }
}
