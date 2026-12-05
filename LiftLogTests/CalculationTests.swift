import Foundation
import Testing
@testable import LiftLog

@Suite("Lifting math")
struct CalculationTests {
    @Test func e1RMUsesEpley() {
        #expect(abs(Lift.e1RM(weight: 100, reps: 5, rpe: nil) - 116.667) < 0.01)
    }

    @Test func e1RMAddsRepsInReserveFromRPE() {
        // RPE 8 = 2 reps in reserve, so 5 reps counts as 7.
        #expect(abs(Lift.e1RM(weight: 100, reps: 5, rpe: 8) - 123.333) < 0.01)
    }

    @Test func e1RMOfASingleIsTheWeight() {
        #expect(Lift.e1RM(weight: 315, reps: 1, rpe: nil) == 315)
        #expect(Lift.e1RM(weight: 0, reps: 5, rpe: nil) == 0)
    }

    @Test func warmupRampClimbsBelowWorkingWeight() {
        let ramp = Lift.warmupRamp(to: 225, bar: 45, step: 5)
        #expect(ramp.first?.weight == 45)
        #expect(ramp.allSatisfy { $0.weight < 225 })
        #expect(zip(ramp, ramp.dropFirst()).allSatisfy { $0.weight < $1.weight })
    }

    @Test func plateLoaderUsesBiggestPlatesFirst() {
        let lb = WeightUnit.lb.defaultPlates
        let load = PlateInventory.load(target: 225, bar: 45, plates: lb)
        #expect(load.perSide == [45, 45])
        #expect(load.exact)
    }

    @Test func plateLoaderReportsClosestWhenInexact() {
        let lb = WeightUnit.lb.defaultPlates
        let load = PlateInventory.load(target: 227, bar: 45, plates: lb)
        #expect(load.achieved == 225)
        #expect(!load.exact)
    }

    @Test func plateLoaderRespectsInventory() {
        let onlyOnePair45 = [PlateSpec(size: 45, pairs: 1), PlateSpec(size: 25, pairs: 2)]
        let load = PlateInventory.load(target: 225, bar: 45, plates: onlyOnePair45)
        // Never loads past the target: 90 a side with one 45 pair is 45 + 25, i.e. 185.
        #expect(load.perSide == [45, 25])
        #expect(load.achieved == 185 && !load.exact)
    }

    @Test func weightStackPinsAtThePlateAndReportsAddOn() {
        let exact = WeightStack.pin(weight: 120, step: 10)
        #expect(exact.plate == 12 && exact.extra == 0)
        let between = WeightStack.pin(weight: 57.5, step: 10)
        #expect(between.plate == 5 && between.extra == 7.5)
        let light = WeightStack.pin(weight: 5, step: 10)
        #expect(light.plate == 1)
    }

    @Test func distanceFollowsWeightUnit() {
        UserDefaults.standard.set("lb", forKey: "unit")
        #expect(Units.distanceSymbol == "yd")
        UserDefaults.standard.set("kg", forKey: "unit")
        #expect(Units.distanceSymbol == "m")
        UserDefaults.standard.set("lb", forKey: "unit")
    }
}
