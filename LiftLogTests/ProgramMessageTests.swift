import Foundation
import Messages
import SwiftData
import Testing
@testable import LiftLog

@Suite("iMessage program bubble & inbox", .serialized)
struct ProgramMessageTests {
    @Test func buildsMSMessageWithRenderedSlotGridAndDecodableURL() throws {
        let ctx = try TestStore.context()
        let bench = TestStore.exercise("Bench Press", .barbell, in: ctx, bar: 45)
        let squat = Exercise(name: "Squat", equipment: .barbell, primary: ["Quads"], barWeight: 45)
        ctx.insert(squat)

        let push = Routine(name: "Push A")
        ctx.insert(push)
        push.insert(bench, in: ctx)

        let legs = Routine(name: "Legs A")
        ctx.insert(legs)
        legs.insert(squat, in: ctx)

        let program = Program.make(named: "PPL + Upper", in: ctx)
        program.add(push, in: ctx)
        program.addRest(in: ctx)
        program.add(legs, in: ctx)
        program.addRest(in: ctx)

        let shared = SharedProgram(program: program)
        let message = try ProgramMessage.make(for: shared)
        let url = try #require(message.url)
        #expect(try SharedProgram.decode(from: url) == shared)

        let layout = try #require(message.layout as? MSMessageTemplateLayout)
        #expect(layout.caption == "PPL + Upper")
        #expect(layout.subcaption == "4 slots · 2 workouts, 2 rest days")
        let image = try #require(layout.image)
        #expect(image.size.width > 300 && image.size.height > 80)

        // Full 14-slot cycle also renders cleanly within compact bubble bounds.
        for i in 0..<10 {
            if i.isMultiple(of: 2) { program.add(push, in: ctx) } else { program.addRest(in: ctx) }
        }
        let maxShared = SharedProgram(program: program)
        #expect(maxShared.slots.count == 14)
        let maxImage = try #require(ProgramMessage.renderImage(for: maxShared))
        #expect(maxImage.size.width == 340)
        #expect(maxImage.size.height < 420)
    }

    @Test func inboxRoutesToRoutinesAndQueuesQuietlyDuringWorkout() throws {
        let ctx = try TestStore.context()
        let ex = TestStore.exercise("Overhead Press", .barbell, in: ctx, bar: 45)
        let r = Routine(name: "Press Day")
        ctx.insert(r)
        r.insert(ex, in: ctx)
        let p = Program.make(named: "Press Focus", in: ctx)
        p.add(r, in: ctx)
        let shared = SharedProgram(program: p)

        let inbox = ProgramInbox()
        #expect(inbox.selectedTab == .start)

        // Idle: switches to Routines tab with no mid-workout notice.
        inbox.handle(url: try shared.appImportURL(), workoutActive: false)
        #expect(inbox.selectedTab == .routines)
        #expect(inbox.pending == shared)
        #expect(inbox.midWorkoutNotice == nil)
        inbox.dismiss()
        #expect(inbox.pending == nil)

        // Mid-workout: queues pending and sets a quiet 1-line notice instead of interrupting.
        let fileURL = try shared.writeTemporaryFile()
        defer { try? FileManager.default.removeItem(at: fileURL) }
        inbox.handle(url: fileURL, workoutActive: true)
        #expect(inbox.pending == shared)
        #expect(inbox.midWorkoutNotice?.contains("Press Focus") == true)

        // Bad URL surfaces an inline error without crashing.
        let badURL = URL(string: "liftlog://program?p=corrupt")!
        inbox.handle(url: badURL, workoutActive: false)
        #expect(inbox.pending == nil)
        #expect(inbox.errorMessage != nil)
    }
}
