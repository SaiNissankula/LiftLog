#if !APPCLIP
import ActivityKit
#endif
import Foundation
import SwiftData
import SwiftUI
import UIKit
import UserNotifications

/// What the right pane (or the closed context strip) shows. Driven by ticking sets,
/// timers ending and the workout moving on. Never by tabs.
enum PaneState: Equatable {
    case idle
    case preSet(WorkoutExercise)
    case resting(WorkoutExercise)
    case exerciseDone(finished: WorkoutExercise, next: WorkoutExercise?)
    case summary

    /// Identity for view transitions: changes when the pane shows something different.
    var key: String {
        switch self {
        case .idle: "idle"
        case .preSet(let we): "pre-\(we.persistentModelID.hashValue)"
        case .resting(let we): "rest-\(we.persistentModelID.hashValue)"
        case .exerciseDone(let d, _): "done-\(d.persistentModelID.hashValue)"
        case .summary: "summary"
        }
    }
}

/// A manual override, chosen by swiping the right pane. The next tick releases it.
enum PanePin: String, CaseIterable, Identifiable {
    case plates, lastSession, trend
    var id: String { rawValue }
    /// The pins the pane offers. The App Clip keeps no history, so only the load view (#97).
    static var available: [PanePin] {
        #if APPCLIP
        [.plates]
        #else
        allCases
        #endif
    }
    var title: String {
        switch self {
        case .plates: "Load"
        case .lastSession: "Last time"
        case .trend: "Trend"
        }
    }
}

struct PRBanner: Equatable {
    var id = UUID()
    var exercise: String
    var lines: [String]
}

/// The live workout. Lives outside any view so folding and unfolding only changes layout.
@Observable
final class WorkoutSession {
    private(set) var workout: Workout?
    var pane: PaneState = .idle
    var current: WorkoutExercise?
    private(set) var restEndsAt: Date?
    private(set) var restStartedAt: Date?
    /// The running rest is the short one between left and right, not a full rest.
    private(set) var sideRest = false
    var restTint: Color { sideRest ? .orange : .liftGreen }
    var restTitle: String { sideRest ? "SWITCH SIDES" : "REST" }
    var pin: PanePin?
    var prBanner: PRBanner?
    /// Closed / tall layout: the full context view is slid over the log.
    var contextExpanded = false
    /// The exercise picker is open: a sheet in one column, the right pane when wide.
    var picking = false
    /// Set when exercises are added, so the log scrolls to them.
    var reveal: PersistentIdentifier?
    /// The summary's "count toward the program / keep pending" choice. Nil: decided by how much
    /// was logged (see `countsForProgram`).
    var programChoice: Bool?

    @ObservationIgnored let context: ModelContext
    #if !APPCLIP
    /// Drops repeated, late and mis-aimed watch commands (#67).
    @ObservationIgnored var watchGate = WatchCommandGate()
    @ObservationIgnored private var activity: Activity<RestActivityAttributes>?
    #endif
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    /// Called with the saved workout, just before the session resets. The App Clip hands it to
    /// the full app from here (#97).
    @ObservationIgnored var onSaved: ((Workout) -> Void)?

    init(context: ModelContext) {
        self.context = context
        resumeIfNeeded()
        Self.shared = self
    }

    /// The app's one session, for App Intents (Action button, Shortcuts) that run in the app.
    private(set) weak static var shared: WorkoutSession?

    var isActive: Bool { workout != nil }
    var isResting: Bool { restEndsAt.map { $0 > Date() } ?? false }

    // MARK: - Start / finish

    func startEmpty() {
        begin(Workout(name: Self.defaultName()))
    }

    /// Starts `routine`. From a program slot, the workout counts for that slot; from anywhere
    /// else it counts only when the routine is the program's next up (#43, decision 1).
    func start(routine: Routine, slot: ProgramSlot? = nil) {
        begin(WorkoutEngine.start(routine: routine, slot: slot, in: context))
    }

    private func begin(_ w: Workout) {
        if w.modelContext == nil { context.insert(w) }
        context.saveOrReport()
        workout = w
        current = w.ordered.first
        visibleSets = []
        pane = current.map { .preSet($0) } ?? .idle
        pin = nil
        contextExpanded = false
        programChoice = nil
        requestNotificationPermission()
    }

    func finish() {
        pane = .summary
        pin = nil
        contextExpanded = true
    }

    func keepTraining() {
        Feedback.tap()
        contextExpanded = false
        if let c = current ?? workout?.ordered.first(where: { !$0.isDone }) {
            pane = .preSet(c)
        } else if let last = workout?.ordered.last {
            pane = .exerciseDone(finished: last, next: nil)
        } else {
            pane = .idle
        }
    }

    /// Whether the workout ticks off its program slot: the summary's choice, else yes once at
    /// least half the planned sets are logged (#43, decision 4).
    var countsForProgram: Bool {
        workout.map { WorkoutEngine.countsForProgram($0, choice: programChoice) } ?? false
    }

    /// Saves the workout: unticked sets and exercises with nothing logged are dropped.
    func save() {
        Feedback.success()
        guard let w = workout else { return }
        WorkoutEngine.finish(w, countsForProgram: countsForProgram, in: context)
        context.saveOrReport("this workout")
        #if !APPCLIP
        PhoneSync.shared.saveToHealthIfNoWatch(start: w.startedAt, end: w.endedAt ?? Date())
        #endif
        onSaved?(w)
        reset()
    }

    func discard() {
        Feedback.destructive()
        if let w = workout { context.delete(w) }
        context.saveOrReport()
        reset()
    }

    private func reset() {
        stopRest()
        workout = nil
        current = nil
        visibleSets = []
        pane = .idle
        pin = nil
        prBanner = nil
        contextExpanded = false
        programChoice = nil
    }

    private func resumeIfNeeded() {
        // A workout the watch is running on its own isn't the phone's to resume (#26).
        var d = FetchDescriptor<Workout>(predicate: #Predicate { $0.endedAt == nil && $0.runningOn == nil },
                                         sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        d.fetchLimit = 1
        guard let w = try? context.fetch(d).first else { return }
        workout = w
        current = w.ordered.first { !$0.isDone } ?? w.ordered.first
        pane = current.map { .preSet($0) } ?? .idle
        if let end = UserDefaults.standard.object(forKey: "restEndsAt") as? Date, end > Date(),
           let start = UserDefaults.standard.object(forKey: "restStartedAt") as? Date {
            restStartedAt = start
            restEndsAt = end
            sideRest = UserDefaults.standard.bool(forKey: "sideRest")
            if let c = current { pane = .resting(c) }
            scheduleRestEnd()
            #if !APPCLIP
            activity = Activity<RestActivityAttributes>.activities.first
            #endif
        }
    }

    /// Takes over a workout the watch started (#26): from here on it runs exactly as if it had
    /// started on the phone, carrying on with the watch's rest timer.
    func adopt(_ w: Workout, restStartedAt: Date?, restEndsAt: Date?) {
        guard workout == nil else { return }
        workout = w
        current = w.ordered.first { !$0.isDone } ?? w.ordered.first
        visibleSets = []
        pin = nil
        contextExpanded = false
        programChoice = nil
        pane = current.map { .preSet($0) } ?? .idle
        if let end = restEndsAt, end > Date(), let c = current {
            self.restStartedAt = restStartedAt ?? Date()
            self.restEndsAt = end
            sideRest = false
            persistRest()
            scheduleRestEnd()
            scheduleNotification(for: c)
            startOrUpdateActivity(for: c)
            pane = .resting(c)
        }
        Feedback.success()
        requestNotificationPermission()
    }

    // MARK: - Exercises and sets

    func add(exercises: [Exercise]) {
        guard let w = workout else { return }
        let firstAdded = WorkoutEngine.add(exercises, to: w, in: context)
        context.saveOrReport()
        reveal = firstAdded?.persistentModelID
        if current == nil || current?.isDone == true, let f = firstAdded {
            current = f
            if !isResting { pane = .preSet(f) }
        }
    }

    @discardableResult
    func addSet(to we: WorkoutExercise, kind: SetKind = .working) -> SetEntry {
        let first = WorkoutEngine.addSet(to: we, kind: kind, in: context)
        context.saveOrReport()
        return first
    }

    func addWarmups(to we: WorkoutExercise) {
        Feedback.tap()
        guard we.exercise?.tracking != .distance, we.exercise?.unilateral != true,
              let first = we.orderedSets.first(where: { $0.kind != .warmup }), first.weight > 0 else { return }
        let ramp = Lift.warmupRamp(to: first.weight, bar: we.exercise?.barWeight ?? 0,
                                   step: Units.current.smallestJump)
        guard !ramp.isEmpty else { return }
        for s in we.orderedSets { s.index += ramp.count }
        for (i, r) in ramp.enumerated() {
            let s = SetEntry(index: i, kind: .warmup, weight: r.weight, reps: r.reps)
            s.workoutExercise = we
            context.insert(s)
        }
        context.saveOrReport()
    }

    // MARK: - Auto-fill

    /// Open sets after this one, of the same kind, in the same exercise. Ticked sets and sets above
    /// are never touched, and warmups don't fill working sets (or the other way round).
    private func setsBelow(_ set: SetEntry) -> [SetEntry] {
        guard !set.isCompleted, let we = set.workoutExercise else { return [] }
        let sets = we.orderedSets
        guard let i = sets.firstIndex(where: { $0 === set }) else { return [] }
        return sets[(i + 1)...].filter { !$0.isCompleted && $0.kind == set.kind }
    }

    private(set) var rejectedWeightSet: PersistentIdentifier?
    private(set) var weightErrorCount = 0

    func requiresWeight(_ set: SetEntry) -> Bool { WorkoutEngine.requiresWeight(set) }

    func rejectWeight(on set: SetEntry) {
        rejectedWeightSet = set.persistentModelID
        weightErrorCount += 1
        Feedback.destructive()
    }

    /// Typing a weight on an open set fills the open sets below it, like Strong and Hevy.
    func setWeight(_ value: Double, on set: SetEntry) {
        if value <= 0, requiresWeight(set) {
            // Keep the open row untickable without copying an unfinished edit to later sets.
            if !set.isCompleted { set.weight = 0 }
            return
        }
        set.weight = value
        for s in setsBelow(set) { s.weight = value }
    }

    /// Same for reps (or distance on a carry).
    func setAmount(_ value: Double, on set: SetEntry) {
        set.amount = value
        for s in setsBelow(set) { s.amount = value }
    }

    func delete(_ set: SetEntry) {
        Feedback.destructive()
        // A left/right pair is one set: deleting either side deletes both.
        if let other = set.workoutExercise?.partner(of: set) { context.delete(other) }
        context.delete(set)
        context.saveOrReport()
    }

    func remove(_ we: WorkoutExercise) {
        Feedback.destructive()
        if current === we { current = nil }
        if case .preSet(let p) = pane, p === we { pane = .idle }
        context.delete(we)
        context.saveOrReport()
        if current == nil, let next = workout?.ordered.first(where: { !$0.isDone && $0 !== we }) {
            current = next
            if !isResting { pane = .preSet(next) }
        }
    }

    func move(_ we: WorkoutExercise, by delta: Int) {
        Feedback.tap()
        guard let list = workout?.ordered, let i = list.firstIndex(where: { $0 === we }) else { return }
        let j = i + delta
        guard list.indices.contains(j) else { return }
        let other = list[j]
        (we.order, other.order) = (other.order, we.order)
        context.saveOrReport()
    }

    /// Links this exercise with the next one into a superset (or unlinks it).
    func toggleSuperset(_ we: WorkoutExercise) {
        Feedback.tap()
        guard let list = workout?.ordered, let i = list.firstIndex(where: { $0 === we }) else { return }
        if we.supersetGroup != nil {
            let g = we.supersetGroup
            for e in list where e.supersetGroup == g { e.supersetGroup = nil }
        } else if i + 1 < list.count {
            let g = (list.compactMap(\.supersetGroup).max() ?? 0) + 1
            we.supersetGroup = g
            list[i + 1].supersetGroup = g
        }
        context.saveOrReport()
    }

    // MARK: - The one event: ticking a set

    /// The set the bottom-left Tick button will complete.
    var tickTarget: SetEntry? { WorkoutEngine.tickTarget(in: workout, current: current) }

    /// Set rows the log shows right now, by `SetEntry.uid`. Reported by each row as it scrolls in
    /// and out of view, so the bottom Tick button never logs a set the user can't see (F16).
    private(set) var visibleSets: Set<String> = []

    func setRow(_ set: SetEntry, isVisible: Bool) {
        if isVisible { visibleSets.insert(set.uid) } else { visibleSets.remove(set.uid) }
    }

    /// Whether the bottom Tick button would log a set that is on screen.
    var tickTargetInView: Bool {
        tickTarget.map { visibleSets.contains($0.uid) } ?? false
    }

    /// The bottom Tick button. It logs `tickTarget` only when that set is on screen; otherwise the
    /// press scrolls the log to it, so an eyes-free tick can't log an exercise you aren't looking at.
    func tickButtonPress() {
        guard let set = tickTarget else { return }
        if tickTargetInView {
            tick(set)
        } else if let we = set.workoutExercise {
            Feedback.tap()
            reveal = we.persistentModelID
        }
    }

    func tick(_ set: SetEntry) {
        guard let we = set.workoutExercise, !set.isCompleted else { return }
        guard !requiresWeight(set) || set.weight > 0 else {
            rejectWeight(on: set)
            return
        }
        // Feel first: the click and haptic go out before any work, so they land with the finger.
        Feedback.setTicked()
        guard let step = WorkoutEngine.tick(set) else { return }
        pin = nil
        // PR check walks the exercise's whole history and saving hits disk. Neither needs to block
        // the frame that shows the tick, so they run right after it.
        Task { @MainActor in
            await Task.yield()
            guard set.isCompleted else { return }
            #if !APPCLIP
            // The App Clip has no history: every first set would be a "PR" (#97).
            showPR(WorkoutEngine.recordPRs(for: set, in: context), exercise: we.name)
            #endif
            context.saveOrReport()
        }

        switch step {
        case .switchSides(let we, let secs):
            current = we
            if secs > 0 {
                startRest(seconds: secs, for: we, sideCompletedAt: set.completedAt)
                pane = .resting(we)
            } else {
                stopRest()
                pane = .preSet(we)
            }
        case .supersetNext(let partner):
            if sideRest { stopRest() }
            current = partner
            pane = .preSet(partner)
        case .rest(let we, let secs):
            current = we
            startRest(seconds: secs, for: we)
            pane = secs > 0 ? .resting(we) : .preSet(we)
        case .exerciseDone(let finished, let next, let secs):
            current = next
            if let next {
                startRest(seconds: secs, for: next)
            } else if sideRest {
                stopRest()
            }
            pane = .exerciseDone(finished: finished, next: next)
        }
    }

    func untick(_ set: SetEntry) {
        Feedback.setUnticked()
        if sideRest, set.completedAt == restStartedAt {
            stopRest()
            if case .resting(let we) = pane { pane = .preSet(we) }
        }
        set.completedAt = nil
        // Reopening a set in another exercise means you're back on that exercise: Tick follows it.
        if let we = set.workoutExercise, current !== we { editing(we) }
        Task { @MainActor in
            await Task.yield()
            for r in set.records ?? [] { context.delete(r) }
            context.saveOrReport()
        }
    }

    /// Working on a set row (typing, copying last time, RPE, set kind, adding sets): that exercise
    /// becomes the current one, so Tick and the context follow it. The pane moves to Before a set;
    /// the timer keeps running.
    func editing(_ we: WorkoutExercise) {
        guard workout != nil else { return }
        if case .summary = pane { return }
        if case .preSet(let p) = pane, p === we { return }
        current = we
        pane = .preSet(we)
    }

    func startNext(_ we: WorkoutExercise) {
        Feedback.tap()
        current = we
        pane = .preSet(we)
        contextExpanded = false
    }

    // MARK: - PRs

    private func showPR(_ lines: [String], exercise: String) {
        guard !lines.isEmpty else { return }
        Feedback.personalRecord()
        let banner = PRBanner(exercise: exercise, lines: lines)
        prBanner = banner
        bannerTask?.cancel()
        bannerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, self?.prBanner?.id == banner.id else { return }
            withAnimation { self?.prBanner = nil }
        }
    }

    // MARK: - Rest timer

    private func startRest(seconds: Int, for next: WorkoutExercise, sideCompletedAt: Date? = nil) {
        guard seconds > 0 else {
            stopRest()
            return
        }
        sideRest = sideCompletedAt != nil
        // Use the tick timestamp so undo can identify its timer, including after resume.
        restStartedAt = sideCompletedAt ?? Date()
        restEndsAt = Date().addingTimeInterval(TimeInterval(seconds))
        persistRest()
        scheduleRestEnd()
        scheduleNotification(for: next)
        startOrUpdateActivity(for: next)
    }

    /// The exercise card's Rest time menu. Changes this workout's rest only; the exercise's default
    /// (used the next time it's added) changes only when asked (#87).
    func setRest(_ seconds: Int, for we: WorkoutExercise, makeDefault: Bool = false) {
        Feedback.select()
        we.restSeconds = seconds
        if makeDefault { we.exercise?.defaultRestSeconds = seconds }
    }

    func adjustRest(by seconds: Int) {
        Feedback.tap()
        guard let end = restEndsAt else { return }
        let newEnd = max(Date().addingTimeInterval(1), end.addingTimeInterval(TimeInterval(seconds)))
        restEndsAt = newEnd
        persistRest()
        scheduleRestEnd()
        if let c = current {
            scheduleNotification(for: c)
            startOrUpdateActivity(for: c)
        }
    }

    func skipRest() {
        Feedback.tap()
        stopRest()
        if case .resting(let we) = pane { pane = .preSet(we) }
    }

    private func scheduleRestEnd() {
        restTask?.cancel()
        guard let end = restEndsAt else { return }
        restTask = Task { [weak self] in
            // Beep on each of the last three seconds, then the chime.
            for mark in [3.0, 2.0, 1.0] {
                let wait = end.timeIntervalSinceNow - mark
                guard wait > -0.5 else { continue }
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                Feedback.countdown()
            }
            let delay = end.timeIntervalSinceNow
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            self?.restTimerEnded()
        }
    }

    private func restTimerEnded() {
        stopRest()
        Feedback.restDone()
        if case .resting(let we) = pane { pane = .preSet(we) }
    }

    private func stopRest() {
        restTask?.cancel()
        restTask = nil
        restEndsAt = nil
        restStartedAt = nil
        sideRest = false
        persistRest()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["rest"])
        endActivity()
    }

    private func persistRest() {
        UserDefaults.standard.set(restEndsAt, forKey: "restEndsAt")
        UserDefaults.standard.set(restStartedAt, forKey: "restStartedAt")
        UserDefaults.standard.set(sideRest, forKey: "sideRest")
    }

    private func nextLabels(for we: WorkoutExercise) -> (String, String) {
        let set = we.nextOpenSet
        let n = set.flatMap { s in we.workingNumber(of: s).map { " · set \($0)\(s.sideSuffix)" } } ?? ""
        return (we.name + n, set.map(\.fullLabel) ?? "")
    }

    // MARK: Notifications and Live Activity

    /// The App Clip asks for ephemeral notifications in its Info.plist instead: no prompt (#97).
    private func requestNotificationPermission() {
        #if !APPCLIP
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-shot") { return }
        #endif
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        #endif
    }

    private func scheduleNotification(for we: WorkoutExercise) {
        guard let end = restEndsAt else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["rest"])
        let (label, target) = nextLabels(for: we)
        let content = UNMutableNotificationContent()
        content.title = "Rest over"
        content.body = target.isEmpty ? label : "\(label): \(target)"
        content.sound = UNNotificationSound(named: UNNotificationSoundName("done.wav"))
        content.interruptionLevel = .timeSensitive
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, end.timeIntervalSinceNow), repeats: false)
        center.add(UNNotificationRequest(identifier: "rest", content: content, trigger: trigger))
    }

    private func startOrUpdateActivity(for we: WorkoutExercise) {
        #if !APPCLIP
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              let end = restEndsAt, let start = restStartedAt else { return }
        let (label, target) = nextLabels(for: we)
        let state = RestActivityAttributes.ContentState(endsAt: end, startedAt: start,
                                                         nextLabel: label, nextTarget: target)
        let content = ActivityContent(state: state, staleDate: end)
        if let id = activity?.id {
            Task.detached {
                await Activity<RestActivityAttributes>.activities.first { $0.id == id }?.update(content)
            }
        } else {
            activity = try? Activity.request(
                attributes: RestActivityAttributes(workoutName: workout?.name ?? "Workout"),
                content: content)
        }
        #endif
    }

    /// No Live Activity in the App Clip: it can't carry the widget extension that draws one.
    private func endActivity() {
        #if !APPCLIP
        guard let id = activity?.id else { return }
        activity = nil
        Task.detached {
            await Activity<RestActivityAttributes>.activities.first { $0.id == id }?.end(nil, dismissalPolicy: .immediate)
        }
        #endif
    }

    static func defaultName() -> String { WorkoutEngine.defaultName() }
}
