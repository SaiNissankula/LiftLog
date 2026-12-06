import Foundation
import Observation
import SwiftData
import SwiftUI

/// What the clip shows outside a workout, and the bookkeeping that hands the workout to the
/// full app. During a workout the root shows `WorkoutView`, driven by `WorkoutSession`.
@Observable
final class ClipModel {
    enum Phase: Equatable {
        /// Opened with no link (from TestFlight, or before the link arrives).
        case waiting
        /// The link didn't decode.
        case broken(String)
        /// A program with several routines: pick one.
        case pick(SharedProgram)
        /// One routine, ready to start.
        case ready(SharedProgram, routine: Int)
        /// The workout is saved; summary and "Get LiftLog".
        case done(ClipSummary)
    }

    private(set) var phase: Phase = .waiting

    @ObservationIgnored private let context: ModelContext

    init(context: ModelContext) {
        self.context = context
    }

    // MARK: - Opening a link

    func open(_ url: URL?, workoutActive: Bool) {
        // A workout in progress keeps going; the new link waits for the next launch.
        guard !workoutActive, let url else { return }
        do {
            let shared = try SharedProgram.decode(from: url)
            let workouts = shared.slots.compactMap(\.routine)
            if Set(workouts).count == 1, let only = workouts.first {
                phase = .ready(shared, routine: only)
            } else {
                phase = .pick(shared)
            }
        } catch {
            Feedback.destructive()
            phase = .broken((error as? LocalizedError)?.errorDescription
                            ?? "This link doesn't hold a LiftLog routine.")
        }
    }

    func choose(_ routine: Int, in shared: SharedProgram) {
        Feedback.select()
        withAnimation(.snappy(duration: 0.22)) { phase = .ready(shared, routine: routine) }
    }

    func backToPicker(_ shared: SharedProgram) {
        Feedback.tap()
        withAnimation(.snappy(duration: 0.22)) { phase = .pick(shared) }
    }

    // MARK: - Starting

    /// Brings the routine into the clip's store and starts it. The routine goes to the app group
    /// right away, so installing the app mid-workout still brings it over.
    func start(_ shared: SharedProgram, routine index: Int, session: WorkoutSession) {
        let single = Self.single(shared, routine: index)
        let token = (try? single.encodedToken()) ?? UUID().uuidString
        // The same routine started again keeps one id, so the app ends up with one copy.
        var state = ClipState.load()
        if state?.token != token {
            guard let made = try? single.importRoutine(at: 0, into: context) else {
                phase = .broken(SharedProgram.ShareError.unreadable.errorDescription ?? "")
                return
            }
            let uid = UUID().uuidString
            made.routine.uid = uid
            context.saveOrReport()
            state = ClipState(token: token, routineUID: uid, program: single,
                              exercises: Dictionary(made.exercises.map { ($0.value.uid, $0.key) },
                                                    uniquingKeysWith: { a, _ in a }))
            state?.save()
        }
        guard let state, let routine = routine(uid: state.routineUID) else {
            ClipState.clear()
            phase = .broken(SharedProgram.ShareError.unreadable.errorDescription ?? "")
            return
        }
        ClipHandoffStore.save(ClipHandoff(routineUID: state.routineUID, routine: state.program))
        session.start(routine: routine)
    }

    private func routine(uid: String) -> Routine? {
        try? context.fetch(FetchDescriptor<Routine>(predicate: #Predicate { $0.uid == uid })).first
    }

    /// One routine of a program as its own one-slot share.
    static func single(_ shared: SharedProgram, routine index: Int) -> SharedProgram {
        guard shared.routines.indices.contains(index) else { return shared }
        let r = shared.routines[index]
        let used = Array(Set(r.items.map(\.exercise))).sorted()
        let remap = Dictionary(uniqueKeysWithValues: used.enumerated().map { ($1, $0) })
        let items = r.items.compactMap { item -> SharedProgram.ItemSpec? in
            guard let i = remap[item.exercise] else { return nil }
            var copy = item
            copy.exercise = i
            return copy
        }
        return SharedProgram(name: r.name, slots: [.init(routine: 0)],
                             routines: [.init(name: r.name, items: items)],
                             exercises: used.compactMap { shared.exercises.indices.contains($0) ? shared.exercises[$0] : nil })
    }

    // MARK: - Finishing

    /// From `WorkoutSession.save()`: hand the workout to the full app and show the summary.
    func workoutSaved(_ w: Workout) {
        if let state = ClipState.load() {
            let logged = ClipHandoff.LoggedWorkout(workout: w) { state.exercises[$0.uid] }
            ClipHandoffStore.save(ClipHandoff(routineUID: state.routineUID, routine: state.program, workout: logged))
        }
        withAnimation(.snappy(duration: 0.25)) { phase = .done(ClipSummary(w)) }
    }

    /// "Do it again" from the summary: back to the routine's start card.
    func again() {
        guard let state = ClipState.load() else { phase = .waiting; return }
        Feedback.tap()
        withAnimation(.snappy(duration: 0.22)) { phase = .ready(state.program, routine: 0) }
    }

    // MARK: - Units

    /// No settings screen in the clip: weights follow the region (kg unless the US system).
    static func chooseDefaultUnit() {
        guard UserDefaults.standard.string(forKey: "unit") == nil else { return }
        let metric = Locale.current.measurementSystem != .us
        UserDefaults.standard.set(metric ? WeightUnit.kg.rawValue : WeightUnit.lb.rawValue, forKey: "unit")
    }
}

/// The routine the clip is running, kept across launches so a workout resumed after the system
/// ended the clip still hands over with the right exercises.
struct ClipState: Codable {
    var token: String
    var routineUID: String
    var program: SharedProgram
    /// Clip exercise uid → index into `program.exercises`.
    var exercises: [String: Int]

    private static let key = "clipState.v1"

    static func load() -> ClipState? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(ClipState.self, from: $0) }
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

/// The numbers on the summary, taken when the workout is saved.
struct ClipSummary: Equatable {
    struct Row: Equatable, Identifiable {
        var id: Int
        var name: String
        var sets: Int
        var best: String
    }

    var name: String
    var duration: TimeInterval
    var sets: Int
    var volume: Double
    var rows: [Row]

    init(_ w: Workout) {
        name = w.name
        duration = w.duration
        sets = w.ordered.reduce(0) { $0 + $1.completedSetCount }
        volume = w.volume
        rows = w.ordered.enumerated().compactMap { i, we in
            guard we.completedSetCount > 0 else { return nil }
            let best = we.completedSets.filter { $0.kind.counts }.max { $0.score < $1.score }
            return Row(id: i, name: we.name, sets: we.completedSetCount, best: best?.fullLabel ?? "–")
        }
    }
}
