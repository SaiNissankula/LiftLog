import Foundation
import SwiftData
import Testing
import LiftLogKit

/// Programs v1 (#43): a cycle of workouts tracked by completion, not dates.
@Suite("Programs", .serialized)
struct ProgramTests {
    final class Store {
        let container: ModelContainer
        let context: ModelContext
        var clock = Date(timeIntervalSince1970: 1_800_000_000)

        init() throws {
            container = try LiftLogStore.container(cloud: false, inMemory: true)
            context = ModelContext(container)
        }

        func routine(_ name: String, muscle: String = "Chest") -> Routine {
            let e = Exercise(name: "\(name) lift", equipment: .barbell, primary: [muscle])
            context.insert(e)
            let r = Routine(name: name)
            context.insert(r)
            r.insert(e, in: context)
            return r
        }

        /// A finished workout of `routine`, started from `slot` of the active version when given.
        @discardableResult
        func log(_ routine: Routine, program: Program? = nil, slot: ProgramSlot? = nil,
                 counts: Bool = true, daysLater: Double = 1, sets: Int = 3, ticked: Int = 3) -> Workout {
            clock = clock.addingTimeInterval(daysLater * 86_400)
            let w = Workout(name: routine.name, routine: routine)
            context.insert(w)
            w.startedAt = clock.addingTimeInterval(-3600)
            for item in routine.orderedItems {
                let we = WorkoutExercise(exercise: item.exercise!, order: item.order)
                context.insert(we)
                we.workout = w
                for i in 0..<sets {
                    let s = SetEntry(index: i, weight: 100, reps: 5)
                    context.insert(s)
                    s.workoutExercise = we
                    if i < ticked { s.completedAt = clock }
                }
            }
            if let program, let slot {
                w.programVersion = program.currentVersion
                w.programSlot = slot.order
                w.countsForProgram = counts
            }
            w.endedAt = clock
            program?.workoutSaved(w)
            return w
        }

        func program(_ routines: [Routine]) -> Program {
            let p = Program.make(named: "PPL", in: context)
            for r in routines { p.add(r, in: context) }
            p.activate(in: context, now: clock)
            return p
        }
    }

    private func names(_ slots: [ProgramSlot]) -> [String] { slots.map { $0.routine?.name ?? "?" } }

    @Test func nextUpIsTheFirstWorkoutNotDoneAndAnyOrderCounts() throws {
        let s = try Store()
        let push = s.routine("Push"), pull = s.routine("Pull"), legs = s.routine("Legs")
        let p = s.program([push, pull, legs])
        #expect(p.nextUp?.routine === push)
        #expect(p.progress == (0, 3))

        // Doing Legs first (any order) leaves Push next up.
        s.log(legs, program: p, slot: p.cycle[2])
        #expect(p.nextUp?.routine === push)
        #expect(names(p.remaining) == ["Push", "Pull"])
        #expect(p.progress == (1, 3))
    }

    @Test func finishingEveryWorkoutCompletesTheCycleAndStartsAgain() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B")
        let p = s.program([a, b])
        s.log(a, program: p, slot: p.cycle[0])
        s.log(b, program: p, slot: p.cycle[1])
        #expect(p.cyclesCompleted == 1)
        #expect(p.progress == (0, 2))
        #expect(p.nextUp?.routine === a)
    }

    @Test func theSameRoutineCanFillTwoSlots() throws {
        let s = try Store()
        let upper = s.routine("Upper"), lower = s.routine("Lower")
        let p = s.program([upper, lower, upper, lower])
        s.log(upper, program: p, slot: p.cycle[0])
        #expect(p.progress == (1, 4))
        #expect(p.nextUp?.routine === lower)
        s.log(lower, program: p, slot: p.cycle[1])
        #expect(p.nextUp === p.cycle[2])
    }

    @Test func pendingAndOffProgramWorkoutsDontCount() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B"), extra = s.routine("Arms")
        let p = s.program([a, b])
        s.log(a, program: p, slot: p.cycle[0], counts: false, ticked: 1)
        s.log(extra)
        #expect(p.progress == (0, 2))
        #expect(p.nextUp?.routine === a)
    }

    @Test func editsMakeANewVersionAndKeepThisCyclesProgress() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B"), c = s.routine("C")
        let p = s.program([a, b])
        let first = try #require(p.currentVersion)
        let ran = s.log(a, program: p, slot: p.cycle[0])

        p.add(c, in: s.context)
        #expect(p.currentVersion?.number == 2)
        #expect(ran.programVersion === first)
        #expect(first.orderedSlots.count == 2)
        #expect(names(p.cycle) == ["A", "B", "C"])
        // The workout logged on version 1 still ticks A off in version 2.
        #expect(p.progress == (1, 3))
        #expect(p.nextUp?.routine === b)

        // Nothing's logged on version 2 yet, so more edits stay in it.
        p.move(fromOffsets: [2], toOffset: 0, in: s.context)
        #expect(p.currentVersion?.number == 2)
        #expect(names(p.cycle) == ["C", "A", "B"])
        p.remove(at: 0, in: s.context)
        #expect(names(p.cycle) == ["A", "B"])
    }

    @Test func aCycleHoldsAtMostFourteenWorkouts() throws {
        let s = try Store()
        let r = s.routine("Full body")
        let p = s.program(Array(repeating: r, count: 14))
        #expect(p.cycle.count == 14)
        #expect(p.add(r, in: s.context) == false)
        #expect(p.cycle.count == 14)
    }

    @Test func onlyOneProgramIsActive() throws {
        let s = try Store()
        let a = s.routine("A")
        let first = s.program([a])
        let second = s.program([a])
        #expect(!first.isActive && second.isActive)
        #expect(Program.active(in: s.context) === second)
    }

    @Test func longBreakOffersResumeOrRestart() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B")
        let p = s.program([a, b])
        s.log(a, program: p, slot: p.cycle[0])
        #expect(p.longBreak(now: s.clock.addingTimeInterval(9 * 86_400)) == nil)
        let later = s.clock.addingTimeInterval(12 * 86_400)
        #expect(p.longBreak(now: later) == 12)

        p.resumeAfterBreak(now: later)
        #expect(p.longBreak(now: later) == nil)
        #expect(p.progress == (1, 2))

        p.breakAnsweredAt = nil
        p.restartCycle(now: later)
        #expect(p.progress == (0, 2))
        #expect(p.longBreak(now: later.addingTimeInterval(86_400)) == nil)
    }

    @Test func overlapHintNamesMusclesTrainedInTheLastTwoDays() throws {
        let s = try Store()
        let legs = s.routine("Legs", muscle: "Quads"), push = s.routine("Push", muscle: "Chest")
        let w = s.log(legs, daysLater: 0)
        let now = try #require(w.endedAt)
        #expect(legs.overlapHint(recent: [w], now: now) == "Quads trained today")
        #expect(legs.overlapHint(recent: [w], now: now.addingTimeInterval(86_400 * 2)) == "Quads trained 2 days ago")
        #expect(legs.overlapHint(recent: [w], now: now.addingTimeInterval(86_400 * 4)) == nil)
        #expect(push.overlapHint(recent: [w], now: now) == nil)
    }

    @Test func loggedShareCountsTickedSets() throws {
        let s = try Store()
        let a = s.routine("A")
        let w = s.log(a, sets: 4, ticked: 2)
        #expect(w.loggedShare == 0.5)
    }

    @Test func programSurvivesAFreshContext() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B")
        let p = s.program([a, b])
        s.log(a, program: p, slot: p.cycle[0])
        try s.context.save()

        let fresh = ModelContext(s.container)
        let loaded = try #require(Program.active(in: fresh))
        #expect(loaded.name == "PPL")
        #expect(loaded.progress == (1, 2))
        #expect(loaded.nextUp?.routine?.name == "B")
    }
}
