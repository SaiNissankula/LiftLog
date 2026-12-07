import Foundation
@preconcurrency import HealthKit
import Observation
import SwiftData
import WatchConnectivity
import WatchKit
import WidgetKit

/// The watch side. Runs workouts of its own (`local`, #26), or mirrors the phone's and sends taps
/// back. Either way it runs a HealthKit workout for heart rate and taps your wrist through the
/// end of rest.
@Observable
final class WatchModel: NSObject, WCSessionDelegate {
    /// What the phone last sent.
    private var phoneState = WatchState()
    var heartRate: Double?
    /// Active energy so far in the watch's own workout.
    var calories: Double?
    var reachable = false
    /// The watch's own store and workout. Nil only if the store couldn't open at all.
    let local: WatchWorkout?
    @ObservationIgnored private let container: ModelContainer?
    @ObservationIgnored private var syncObserver: NSObjectProtocol?
    @ObservationIgnored private var lastRestEnd: Date?

    /// The phone runs a workout and the watch is its remote.
    var phoneActive: Bool { phoneState.active && local?.isActive != true }
    /// The watch runs a workout of its own.
    var localActive: Bool { local?.isActive == true }

    /// What the screens show: the watch's own workout, else the phone's. Idle, the next routine
    /// comes from the watch's own copy of the library when it has one.
    var state: WatchState {
        if let local {
            _ = local.revision
            if local.isActive { return local.state }
            if !phoneState.active, let next = local.upNext {
                var st = WatchState()
                st.upNext = next.name
                st.programLine = local.programLine
                st.restNext = local.restNext
                return st
            }
        }
        return phoneState
    }

    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var workout: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var pendingConfig: HKWorkoutConfiguration?

    /// `-uiTest`: an in-memory store with a sample routine, no iCloud, no phone, no HealthKit.
    #if DEBUG
    static let uiTesting = ProcessInfo.processInfo.arguments.contains("-uiTest")
    #else
    static let uiTesting = false
    #endif

    override init() {
        #if CLOUDKIT
        let cloud = true
        #else
        let cloud = false
        #endif
        var (container, problem) = StoreLoader.open(cloud: cloud)
        #if DEBUG
        if Self.uiTesting, let fresh = try? LiftLogStore.container(cloud: false, inMemory: true) {
            // UI tests start from an empty store with no rest left over from a past run.
            (container, problem) = (fresh, nil)
            for key in ["watchRestEndsAt", "watchRestStartedAt", "watchSideRest"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        #endif
        if case .cannotOpen = problem {
            self.container = nil
            local = nil
        } else {
            self.container = container
            // The watch can be installed without the iPhone app, so it seeds the built-in library
            // like the phone does. When iCloud brings the phone's copies, maintenance merges the
            // duplicates by seed key (#66).
            SeedData.seedIfNeeded(container.mainContext)
            StoreMaintenance.run(container.mainContext)
            local = WatchWorkout(context: container.mainContext)
        }
        super.init()
        #if DEBUG
        if Self.uiTesting {
            if let local { WatchDemo.seed(local) }
            return
        }
        #endif
        if let container = self.container {
            syncObserver = StoreMaintenance.runAfterSyncs(container)
        }
        if localActive { startHealthWorkout() }
        lastRestEnd = local?.restEndsAt
        scheduleRestHaptics()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    // MARK: Commands

    func send(_ cmd: WatchCommand) {
        if case .tick = cmd, state.requiresWeight == true, state.weight <= 0 {
            WKInterfaceDevice.current().play(.failure)
            return
        }
        if let local, local.isActive {
            runLocally(cmd, local)
            return
        }
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        // The phone runs each envelope once, only within 30 s, and only on the set shown here
        // (#67), so the queued fallback after a failed message is safe.
        let envelope = WatchEnvelope(cmd, setUID: state.setUID).encoded()
        if s.isReachable {
            s.sendMessage(envelope, replyHandler: nil) { _ in
                s.transferUserInfo(envelope)
            }
        } else {
            s.transferUserInfo(envelope)
        }
        // Show the result straight away; the phone's next update confirms it.
        switch cmd {
        case .tick:
            WKInterfaceDevice.current().play(.success)
        case .adjustReps(let d):
            phoneState.reps = max(0, phoneState.reps + d * (phoneState.repsUnit == nil ? 1 : 5))
            WKInterfaceDevice.current().play(.click)
        case .adjustWeight(let d):
            phoneState.weight = max(0, phoneState.weight + Double(d) * (phoneState.weightStep ?? (phoneState.unit == "kg" ? 2.5 : 5)))
            WKInterfaceDevice.current().play(.click)
        case .skipRest:
            phoneState.restEndsAt = nil
            restTask?.cancel()
            WKInterfaceDevice.current().play(.click)
        case .press:
            break
        case .adjustRest(let secs):
            if let end = phoneState.restEndsAt {
                phoneState.restEndsAt = max(Date().addingTimeInterval(1), end.addingTimeInterval(TimeInterval(secs)))
                scheduleRestHaptics()
            }
            WKInterfaceDevice.current().play(.click)
        }
    }

    // MARK: The watch's own workout (#26)

    private func runLocally(_ cmd: WatchCommand, _ local: WatchWorkout) {
        switch cmd {
        case .tick:
            WKInterfaceDevice.current().play(local.tick() ? .success : .failure)
        case .adjustReps(let d):
            local.adjustAmount(by: d)
            WKInterfaceDevice.current().play(.click)
        case .adjustWeight(let d):
            local.adjustWeight(by: d)
            WKInterfaceDevice.current().play(.click)
        case .skipRest:
            local.stopRest()
            WKInterfaceDevice.current().play(.click)
        case .adjustRest(let secs):
            local.adjustRest(by: secs)
            WKInterfaceDevice.current().play(.click)
        case .press:
            break
        }
        localChanged()
    }

    /// Starts the next routine (or the one picked) on the watch, with heart rate.
    func startLocal(_ routine: Routine? = nil) {
        guard let local, !local.isActive, !phoneState.active else { return }
        if let routine { local.start(routine) } else { local.startUpNext() }
        WKInterfaceDevice.current().play(.start)
        startHealthWorkout()
        localChanged()
    }

    func startLocalEmpty() {
        guard let local, !local.isActive, !phoneState.active else { return }
        local.startEmpty()
        WKInterfaceDevice.current().play(.start)
        startHealthWorkout()
        localChanged()
    }

    func finishLocal() {
        guard let local, local.isActive else { return }
        let avg = builder?.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?
            .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        let kcal = builder?.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?
            .doubleValue(for: .kilocalorie())
        local.finish(heartRate: avg, calories: kcal)
        endHealthWorkout()
        WKInterfaceDevice.current().play(.success)
        localChanged()
    }

    func discardLocal() {
        guard let local, local.isActive else { return }
        local.discard()
        endHealthWorkout(save: false)
        WKInterfaceDevice.current().play(.retry)
        localChanged()
    }

    func addExerciseLocal(_ exercise: Exercise) {
        local?.addExercise(exercise)
        WKInterfaceDevice.current().play(.click)
        localChanged()
    }

    func addSetLocal() {
        local?.addSet()
        WKInterfaceDevice.current().play(.click)
        localChanged()
    }

    func cycleRPELocal() {
        local?.cycleRPE()
        WKInterfaceDevice.current().play(.click)
        localChanged()
    }

    func setWeightLocal(_ value: Double) {
        local?.setWeight(value)
        localChanged()
    }

    func setAmountLocal(_ value: Double) {
        local?.setAmount(value)
        localChanged()
    }

    /// ‹ › on the set screen: any set of the workout, ticked ones too.
    func moveLocal(by step: Int) {
        local?.move(by: step)
        WKInterfaceDevice.current().play(.click)
        localChanged()
    }

    /// Tapping an exercise in the workout list opens its next open set.
    func openLocal(_ we: WorkoutExercise) {
        local?.open(we)
        localChanged()
    }

    /// After any change to the watch's own workout: rest haptics, complications, and the phone's
    /// take-over bar.
    private func localChanged() {
        let end = local?.restEndsAt
        if end != lastRestEnd {
            lastRestEnd = end
            scheduleRestHaptics()
        }
        let st = state
        ComplicationStore.save(st)
        WidgetCenter.shared.reloadAllTimelines()
        sendStatus()
    }

    /// Tells the phone whether the watch is running a workout of its own. The phone shows its
    /// "Make phone primary" bar from this; the watch itself never asks (Sai, Dec 7).
    private func sendStatus() {
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated else { return }
        var ctx: [String: Any] = ["watchIdle": true]
        if let status = local?.status, let data = try? JSONEncoder().encode(status) {
            ctx = ["watchWorkout": data]
        }
        try? s.updateApplicationContext(ctx)
    }

    /// The phone took over: hand the workout over and go back to being its remote. Heart rate
    /// keeps running; it ends when the phone's workout does.
    private func handOff() -> [String: Any] {
        guard let snap = local?.handOff() else { return [:] }
        localChanged()
        return snap.encoded()
    }

    /// The Action button. Starting is instant on the watch (heart rate begins); the phone starts
    /// the routine. Mid-workout a press skips rest if it's running, otherwise ticks the next set.
    func actionButtonPress() {
        if !state.active {
            // The watch starts its own workout when it has routines; else the phone does.
            if local?.upNext != nil || local?.routines.isEmpty == false {
                startLocal()
                return
            }
            startHealthWorkout()
            send(.press)
            WKInterfaceDevice.current().play(.start)
        } else if state.isResting {
            send(.skipRest)
        } else if state.hasSet {
            send(.tick)
        } else {
            WKInterfaceDevice.current().play(.failure)
        }
    }

    private func apply(_ new: WatchState) {
        let old = phoneState
        phoneState = new
        // While the watch runs its own workout, the phone's state only matters for later.
        guard !localActive else { return }
        if new.restEndsAt != old.restEndsAt { scheduleRestHaptics() }
        if new.active && workout == nil { startHealthWorkout() }
        if !new.active && old.active { endHealthWorkout() }
        if new != old {
            ComplicationStore.save(new)
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: Rest haptics

    private func scheduleRestHaptics() {
        restTask?.cancel()
        guard let end = state.restEndsAt, end > Date() else { return }
        restTask = Task { [weak self] in
            for mark in [3.0, 2.0, 1.0] {
                let wait = end.timeIntervalSinceNow - mark
                guard wait > -0.5 else { continue }
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard !Task.isCancelled else { return }
                WKInterfaceDevice.current().play(.click)
            }
            let delay = end.timeIntervalSinceNow
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard !Task.isCancelled else { return }
            WKInterfaceDevice.current().play(.notification)
            guard let self else { return }
            if self.localActive {
                self.local?.stopRest()
                self.lastRestEnd = nil
            } else {
                self.phoneState.restEndsAt = nil
            }
        }
    }

    // MARK: Heart rate

    /// The phone launches the app with a workout configuration via `startWatchApp`.
    func startHealthWorkout(_ config: HKWorkoutConfiguration? = nil) {
        guard !Self.uiTesting, HKHealthStore.isHealthDataAvailable(), workout == nil else { return }
        if let config { pendingConfig = config }
        let types: Set<HKSampleType> = [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        health.requestAuthorization(toShare: [HKObjectType.workoutType()], read: types) { [weak self] ok, _ in
            guard ok else { return }
            Task { @MainActor in self?.beginSession() }
        }
    }

    private func beginSession() {
        guard workout == nil else { return }
        let cfg = pendingConfig ?? {
            let c = HKWorkoutConfiguration()
            c.activityType = .traditionalStrengthTraining
            c.locationType = .indoor
            return c
        }()
        do {
            let session = try HKWorkoutSession(healthStore: health, configuration: cfg)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: health, workoutConfiguration: cfg)
            builder.delegate = self
            workout = session
            self.builder = builder
            let start = state.startedAt ?? Date()
            session.startActivity(with: start)
            builder.beginCollection(withStart: start) { _, _ in }
        } catch {
            workout = nil
        }
    }

    /// Ends the HealthKit workout; it is saved to Health with heart rate and calories, unless the
    /// workout was discarded.
    private func endHealthWorkout(save: Bool = true) {
        guard let session = workout, let builder else { return }
        session.end()
        builder.endCollection(withEnd: Date()) { _, _ in
            if save { builder.finishWorkout { _, _ in } } else { builder.discardWorkout() }
        }
        workout = nil
        self.builder = nil
        heartRate = nil
        calories = nil
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let st = WatchState.decode(session.receivedApplicationContext)
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachable = reachable
            if let st { self.apply(st) }
            self.sendStatus()
            if reachable { WCSession.default.sendMessage(["hello": true], replyHandler: nil, errorHandler: nil) }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachable = reachable
            if reachable { WCSession.default.sendMessage(["hello": true], replyHandler: nil, errorHandler: nil) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext ctx: [String: Any]) {
        guard let st = WatchState.decode(ctx) else { return }
        Task { @MainActor in self.apply(st) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let st = WatchState.decode(message) else { return }
        Task { @MainActor in self.apply(st) }
    }

    /// The phone's "Make phone primary" (#26).
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any],
                             replyHandler: @escaping ([String: Any]) -> Void) {
        guard message["takeover"] != nil else {
            replyHandler([:])
            return
        }
        let reply = UncheckedReply(send: replyHandler)
        Task { @MainActor in reply.send(self.handOff()) }
    }
}

extension WatchModel: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let hr = HKQuantityType(.heartRate), energy = HKQuantityType(.activeEnergyBurned)
        if collectedTypes.contains(energy), let kcal = workoutBuilder.statistics(for: energy)?.sumQuantity()?
            .doubleValue(for: .kilocalorie()) {
            Task { @MainActor in self.calories = kcal }
        }
        guard collectedTypes.contains(hr),
              let q = workoutBuilder.statistics(for: hr)?.mostRecentQuantity() else { return }
        let bpm = q.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        Task { @MainActor in self.heartRate = bpm }
    }
}

/// WatchConnectivity's reply handler isn't Sendable; it's called once, from the main actor.
private nonisolated struct UncheckedReply: @unchecked Sendable {
    let send: ([String: Any]) -> Void
}
