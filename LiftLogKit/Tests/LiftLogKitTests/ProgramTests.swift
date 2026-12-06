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

        func program(_ routines: [Routine?]) -> Program {
            let p = Program.make(named: "PPL", in: context)
            for r in routines {
                if let r { p.add(r, in: context) } else { p.addRest(in: context) }
            }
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

    @Test func aCycleHoldsAtMostFourteenSlotsRestIncluded() throws {
        let s = try Store()
        let r = s.routine("Full body")
        let p = s.program(Array(repeating: r, count: 13))
        #expect(p.addRest(in: s.context))
        #expect(p.cycle.count == 14)
        #expect(p.add(r, in: s.context) == false)
        #expect(p.addRest(in: s.context) == false)
        #expect(p.cycle.count == 14)
    }

    // MARK: Rest slots (#43, decision 7 as changed on Dec 6)

    @Test func aRestSlotFillsInAfterADayWithNoWorkout() throws {
        let s = try Store()
        let push = s.routine("Push"), legs = s.routine("Legs")
        let p = s.program([push, nil, legs])
        s.log(push, program: p, slot: p.cycle[0], daysLater: 1)
        let pushDay = s.clock
        #expect(p.nextUp?.isRest == true, "rest is next on the day you trained")
        #expect(p.nextWorkout?.routine === legs, "the Action button still has a workout to start")
        // The next day hasn't ended yet: rest is still next.
        #expect(p.state(now: pushDay.addingTimeInterval(86_400)).done == [0])
        // A whole day with no workout has passed: rest is done.
        let st = p.state(now: pushDay.addingTimeInterval(2 * 86_400))
        #expect(st.done == [0, 1])
        #expect(st.rested == [1])
    }

    @Test func trainingWhileRestIsNextStepsOverIt() throws {
        let s = try Store()
        let push = s.routine("Push"), legs = s.routine("Legs")
        let p = s.program([push, nil, nil, legs])
        s.log(push, program: p, slot: p.cycle[0], daysLater: 1)
        #expect(p.nextUp?.isRest == true)
        s.log(legs, program: p, slot: p.cycle[3], daysLater: 1)
        #expect(p.cyclesCompleted == 1, "stepping over both rests finished the cycle")
        #expect(p.restsSkipped == 2)
        #expect(p.restsTaken == 0)
    }

    @Test func anOffProgramWorkoutStillMeansTheDayWasntRest() throws {
        let s = try Store()
        let push = s.routine("Push"), arms = s.routine("Arms"), legs = s.routine("Legs")
        let p = s.program([push, nil, legs])
        s.log(push, program: p, slot: p.cycle[0], daysLater: 1)
        s.log(arms, daysLater: 1)
        // The arms day counted as training, so only the day after it is an empty day.
        #expect(p.state(now: s.clock.addingTimeInterval(86_400)).rested.isEmpty)
        #expect(p.state(now: s.clock.addingTimeInterval(2 * 86_400)).rested == [1])
    }

    @Test func aRestAtTheEndCompletesTheCycleByItself() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B")
        let p = s.program([a, b, nil])
        s.log(a, program: p, slot: p.cycle[0])
        s.log(b, program: p, slot: p.cycle[1])
        #expect(p.cyclesCompleted == 0)
        p.rollOver(now: s.clock.addingTimeInterval(2 * 86_400))
        #expect(p.cyclesCompleted == 1)
        #expect(p.restsTaken == 1)
        #expect(p.progress.done == 0)
        #expect(p.nextUp?.routine === a)
    }

    @Test func restSlotsSurviveANewVersion() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B")
        let p = s.program([a, nil, b])
        s.log(a, program: p, slot: p.cycle[0])
        p.addRest(in: s.context)
        #expect(p.currentVersion?.number == 2)
        #expect(p.cycle.map(\.title) == ["A", "Rest", "B", "Rest"])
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
    @Test func balanceShowsTheLastSevenDaysNextToThePlan() throws {
        let s = try Store()
        let push = s.routine("Push", muscle: "Chest"), legs = s.routine("Legs", muscle: "Quads")
        let arms = s.routine("Arms", muscle: "Biceps")
        let p = s.program([push, legs])
        let old = s.log(push, program: p, slot: p.cycle[0], daysLater: 1, ticked: 3)
        let recent = s.log(legs, program: p, slot: p.cycle[1], daysLater: 7, ticked: 2)
        let extra = s.log(arms, daysLater: 1, ticked: 1)
        let window = Program.lastSevenDays(now: s.clock)

        let rows = p.balance(workouts: [old, recent, extra], in: window)
        let planChest = p.plannedSets.first { $0.muscle == "Chest" }?.sets ?? 0
        #expect(planChest > 0)
        // Push ended 8 days ago, outside the window; off-program Arms still counts.
        #expect(rows.map(\.muscle) == ["Chest", "Quads", "Biceps"])
        #expect(rows[0] == MuscleBalance(muscle: "Chest", done: 0, planned: planChest))
        #expect(rows[1].done == 2)
        #expect(rows[2] == MuscleBalance(muscle: "Biceps", done: 1, planned: 0))
    }

    @Test func adherenceCountsDroppedWorkoutsAndRests() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B"), c = s.routine("C")
        let p = s.program([a, nil, b, c])
        #expect(p.plannedWorkoutsDone == nil)
        #expect(p.restsAsPlanned == nil)
        s.log(a, program: p, slot: p.cycle[0], daysLater: 0.1)
        p.restartCycle(now: s.clock)
        // B and C were dropped; the rest day isn't a workout.
        #expect(p.plannedWorkoutsDone! == (1, 3))
        s.log(a, program: p, slot: p.cycle[0], daysLater: 0.1)
        s.log(b, program: p, slot: p.cycle[2], daysLater: 0.1)
        s.log(c, program: p, slot: p.cycle[3], daysLater: 0.1)
        #expect(p.cyclesCompleted == 1)
        #expect(p.plannedWorkoutsDone! == (4, 6))
        #expect(p.restsAsPlanned! == (0, 1))
    }

    @Test func insertPutsASlotWhereItWasDropped() throws {
        let s = try Store()
        let a = s.routine("A"), b = s.routine("B"), c = s.routine("C")
        let p = s.program([a, b])
        #expect(p.insert(c, at: 1, in: s.context))
        #expect(p.cycle.map(\.title) == ["A", "C", "B"])
        #expect(p.insert(nil, at: 0, in: s.context))
        #expect(p.cycle.map(\.title) == ["Rest", "A", "C", "B"])
        #expect(p.insert(nil, at: nil, in: s.context))
        #expect(p.cycle.map(\.title) == ["Rest", "A", "C", "B", "Rest"])
        for _ in 0..<9 { p.insert(a, at: 2, in: s.context) }
        #expect(p.cycle.count == Program.maxSlots)
        #expect(!p.insert(b, at: 0, in: s.context))
    }
}
