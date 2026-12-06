import Foundation
@preconcurrency import HealthKit
import WatchConnectivity

/// Keeps the watch in step with the workout on the phone, and runs the watch's commands.
final class PhoneSync: NSObject, WCSessionDelegate {
    static let shared = PhoneSync()

    /// Runs a command from the watch. Set by the app once the workout session exists.
    var onCommand: ((WatchEnvelope) -> Void)?
    private var last: WatchState?
    private let health = HKHealthStore()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func push(_ state: WatchState) {
        let wasActive = last?.active ?? false
        last = state
        if state.active && !wasActive { launchWatchApp() }
        let s = WCSession.default
        guard WCSession.isSupported(), s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        try? s.updateApplicationContext(state.encoded())
        if s.isReachable {
            s.sendMessage(state.encoded(), replyHandler: nil, errorHandler: nil)
        }
    }

    /// Opens LiftLog on the watch with a strength workout, so heart rate starts without touching it.
    private func launchWatchApp() {
        guard HKHealthStore.isHealthDataAvailable(), WCSession.default.isWatchAppInstalled else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = .traditionalStrengthTraining
        config.locationType = .indoor
        health.startWatchApp(with: config) { _, _ in }
    }

    /// Without the watch app, the phone saves the workout to Health itself (no heart rate).
    /// With it, the watch's own workout session saves it, so this stays quiet to avoid duplicates.
    func saveToHealthIfNoWatch(start: Date, end: Date) {
        let s = WCSession.default
        if WCSession.isSupported(), s.activationState == .activated, s.isPaired, s.isWatchAppInstalled { return }
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let store = health
        store.requestAuthorization(toShare: [HKObjectType.workoutType()], read: []) { ok, _ in
            guard ok else { return }
            let cfg = HKWorkoutConfiguration()
            cfg.activityType = .traditionalStrengthTraining
            cfg.locationType = .indoor
            let builder = HKWorkoutBuilder(healthStore: store, configuration: cfg, device: .local())
            builder.beginCollection(withStart: start) { _, _ in
                builder.endCollection(withEnd: end) { _, _ in
                    builder.finishWorkout { _, _ in }
                }
            }
        }
    }

    // MARK: WCSessionDelegate

    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in
            if let last = self.last { self.push(last) }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        WCSession.default.activate()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        let reachable = session.isReachable
        Task { @MainActor in
            if let last = self.last, reachable { self.push(last) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    nonisolated private func handle(_ dict: [String: Any]) {
        // Builds before #67 sent bare commands; treat one as just sent, with no set to check.
        guard let cmd = WatchEnvelope.decode(dict) ?? WatchCommand.decode(dict).map({ WatchEnvelope($0) }) else {
            // The watch asking for the current state when it opens.
            if dict["hello"] != nil {
                Task { @MainActor in if let last = self.last { self.push(last) } }
            }
            return
        }
        Task { @MainActor in self.onCommand?(cmd) }
    }
}

extension WorkoutSession {
    /// Everything the watch needs, recomputed whenever the workout changes.
    var watchState: WatchState {
        var st = WatchState()
        guard let w = workout else {
            st.upNext = upNextRoutine()?.name
            if let p = Program.active(in: context), !p.cycle.isEmpty {
                let progress = p.progress
                st.programLine = "\(p.name.isEmpty ? "Program" : p.name) · \(progress.done) of \(progress.total)"
                st.restNext = p.nextUp?.isRest ?? false
            }
            return st
        }
        st.active = true
        st.workoutName = w.name
        st.startedAt = w.startedAt
        st.unit = Units.symbol
        st.weightStep = Units.current.smallestJump
        let all = w.ordered.flatMap(\.orderedSets).filter { $0.kind != .warmup && $0.isSetMarker }
        st.totalSets = all.count
        st.doneSets = all.filter(\.isCompleted).count
        if let s = tickTarget, let we = s.workoutExercise {
            st.hasSet = true
            st.setUID = s.uid
            st.exercise = we.name
            if let n = we.workingNumber(of: s) {
                let total = we.orderedSets.filter { $0.kind != .warmup && $0.isSetMarker }.count
                st.setTitle = "Set \(n) of \(total)" + (s.side.map { " · \($0 == .left ? "Left" : "Right")" } ?? "")
            } else {
                st.setTitle = "Warmup"
            }
            st.requiresWeight = requiresWeight(s)
            st.weight = s.weight
            st.reps = s.isDistance ? Int(s.distance) : s.reps
            st.repsUnit = s.isDistance ? Units.distanceSymbol : nil
        }
        if isResting {
            st.restStartedAt = restStartedAt
            st.restEndsAt = restEndsAt
            st.restLabel = sideRest ? "Switch sides" : nil
        }
        return st
    }

    /// A command from the watch, run only if it's new, recent and still about the set up next.
    func handle(_ envelope: WatchEnvelope, now: Date = Date()) {
        guard watchGate.check(envelope, currentSetUID: tickTarget?.uid, now: now) == .run else { return }
        handle(envelope.command)
    }

    func handle(_ cmd: WatchCommand) {
        switch cmd {
        case .tick:
            if let s = tickTarget { tick(s) }
        case .press:
            actionButtonPress()
        case .skipRest:
            skipRest()
        case .adjustRest(let secs):
            adjustRest(by: secs)
        case .adjustReps(let d):
            if let s = tickTarget {
                // Carries step 5 yd / 5 m at a time.
                s.amount = max(0, s.amount + Double(d) * (s.isDistance ? Units.distanceStep : 1))
                context.saveOrReport()
            }
        case .adjustWeight(let d):
            if let s = tickTarget {
                s.weight = max(0, s.weight + Double(d) * Units.current.smallestJump)
                context.saveOrReport()
            }
        }
    }
}
