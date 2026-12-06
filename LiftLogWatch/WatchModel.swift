import Foundation
@preconcurrency import HealthKit
import Observation
import WatchConnectivity
import WatchKit
import WidgetKit

/// The watch side: mirrors the phone's workout, sends taps back, runs a HealthKit workout
/// for heart rate, and taps your wrist through the end of rest.
@Observable
final class WatchModel: NSObject, WCSessionDelegate {
    var state = WatchState()
    var heartRate: Double?
    var reachable = false

    @ObservationIgnored private let health = HKHealthStore()
    @ObservationIgnored private var workout: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var restTask: Task<Void, Never>?
    @ObservationIgnored private var pendingConfig: HKWorkoutConfiguration?

    override init() {
        super.init()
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
            state.reps = max(0, state.reps + d * (state.repsUnit == nil ? 1 : 5))
            WKInterfaceDevice.current().play(.click)
        case .adjustWeight(let d):
            state.weight = max(0, state.weight + Double(d) * (state.weightStep ?? (state.unit == "kg" ? 2.5 : 5)))
            WKInterfaceDevice.current().play(.click)
        case .skipRest:
            state.restEndsAt = nil
            restTask?.cancel()
            WKInterfaceDevice.current().play(.click)
        case .press:
            break
        case .adjustRest(let secs):
            if let end = state.restEndsAt {
                state.restEndsAt = max(Date().addingTimeInterval(1), end.addingTimeInterval(TimeInterval(secs)))
                scheduleRestHaptics()
            }
            WKInterfaceDevice.current().play(.click)
        }
    }

    /// The Action button. Starting is instant on the watch (heart rate begins); the phone starts
    /// the routine. Mid-workout a press skips rest if it's running, otherwise ticks the next set.
    func actionButtonPress() {
        if !state.active {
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
        let old = state
        state = new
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
            self?.state.restEndsAt = nil
        }
    }

    // MARK: Heart rate

    /// The phone launches the app with a workout configuration via `startWatchApp`.
    func startHealthWorkout(_ config: HKWorkoutConfiguration? = nil) {
        guard HKHealthStore.isHealthDataAvailable(), workout == nil else { return }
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

    /// Ends the HealthKit workout; it is saved to Health with heart rate and calories.
    private func endHealthWorkout() {
        guard let session = workout, let builder else { return }
        session.end()
        builder.endCollection(withEnd: Date()) { _, _ in
            builder.finishWorkout { _, _ in }
        }
        workout = nil
        self.builder = nil
        heartRate = nil
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        let st = WatchState.decode(session.receivedApplicationContext)
        let reachable = session.isReachable
        Task { @MainActor in
            self.reachable = reachable
            if let st { self.apply(st) }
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
}

extension WatchModel: HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    nonisolated func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let hr = HKQuantityType(.heartRate)
        guard collectedTypes.contains(hr),
              let q = workoutBuilder.statistics(for: hr)?.mostRecentQuantity() else { return }
        let bpm = q.doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        Task { @MainActor in self.heartRate = bpm }
    }
}
