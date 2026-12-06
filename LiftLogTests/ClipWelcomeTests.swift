import Foundation
import SwiftData
import Testing
@testable import LiftLog

@Suite("App Clip takeover", .serialized)
struct ClipWelcomeTests {
    /// The entitlements read the domain from the LIFTLOG_LINK_DOMAIN build setting; the links
    /// from `SharedProgram.linkDomain`. They must stay the same (#97).
    @Test func linkDomainMatchesTheBuildSetting() {
        let fromBuild = Bundle.main.object(forInfoDictionaryKey: "LiftLogLinkDomain") as? String
        #expect(fromBuild == SharedProgram.linkDomain)
    }

    @Test func launchImportsOnceAndOffersTheRoutine() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("clip-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let defaults = try #require(UserDefaults(suiteName: "clip-welcome-\(UUID().uuidString)"))

        // What the clip leaves: a one-routine share and a logged workout.
        let clip = try TestStore.context()
        let bench = TestStore.exercise("Bench Press", .barbell, in: clip, bar: 45)
        let r = Routine(name: "Push A")
        clip.insert(r)
        r.insert(bench, in: clip)
        let shared = SharedProgram(routine: r)
        let set = ClipHandoff.LoggedSet(index: 0, weight: 135, reps: 5, completedAt: Date())
        let logged = ClipHandoff.LoggedWorkout(
            uid: UUID().uuidString, name: "Push A", startedAt: Date().addingTimeInterval(-1800), endedAt: Date(),
            unit: "lb", exercises: [.init(exercise: 0, order: 0, restSeconds: 120, sets: [set])])
        ClipHandoffStore.save(ClipHandoff(routine: shared, workout: logged), directory: dir)

        let app = try TestStore.context()
        #expect(ClipWelcome.importFromClip(app, directory: dir, defaults: defaults).count == 1)
        let uid = try #require(defaults.string(forKey: ClipWelcome.routineKey))
        let routine = try #require(try app.fetch(FetchDescriptor<Routine>()).first)
        #expect(routine.uid == uid)
        #expect(routine.workouts?.count == 1)

        // Next launch: nothing waiting, nothing added.
        #expect(ClipWelcome.importFromClip(app, directory: dir, defaults: defaults).isEmpty)
        #expect(try app.fetchCount(FetchDescriptor<Workout>()) == 1)
        #expect(try app.fetchCount(FetchDescriptor<Routine>()) == 1)
    }
}
