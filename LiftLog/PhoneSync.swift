import Foundation
@preconcurrency import HealthKit
import Observation
import SwiftData
import SwiftUI
import WatchConnectivity

/// Keeps the watch in step with the workout on the phone, and runs the watch's commands.
@Observable
final class PhoneSync: NSObject, WCSessionDelegate {
    static let shared = PhoneSync()

    /// Runs a command from the watch. Set by the app once the workout session exists.
    @ObservationIgnored var onCommand: ((WatchEnvelope) -> Void)?
    @ObservationIgnored private var last: WatchState?
    @ObservationIgnored private let health = HKHealthStore()
    /// A workout the watch started and is running on its own (#26). Drives the take-over bar.
    private(set) var watchWorkout: WatchWorkoutStatus?
    private(set) var takingOver = false
    /// Why the last take-over didn't happen, shown in the bar.
    private(set) var takeoverProblem: String?

    func activate() {
        #if DEBUG
        // Simulator check of the take-over bar (#26).
        if ProcessInfo.processInfo.arguments.contains("-watchBar") {
            watchWorkout = WatchWorkoutStatus(uid: "demo", name: "Pull A", startedAt: Date(timeIntervalSinceNow: -872), setsDone: 6)
        }
        #endif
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
        let status = Self.watchStatus(session.receivedApplicationContext)
        Task { @MainActor in
            if let last = self.last { self.push(last) }
            if let status { self.setWatchStatus(status) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext ctx: [String: Any]) {
        guard let status = Self.watchStatus(ctx) else { return }
        Task { @MainActor in self.setWatchStatus(status) }
    }

    /// The watch's application context says whether it is running a workout of its own. Nil when
    /// the context doesn't say (an older watch build).
    nonisolated static func watchStatus(_ ctx: [String: Any]) -> WatchWorkoutStatus?? {
        guard ctx["watchWorkout"] != nil || ctx["watchIdle"] != nil else { return nil }
        return .some((ctx["watchWorkout"] as? Data).flatMap { try? JSONDecoder().decode(WatchWorkoutStatus.self, from: $0) })
    }

    func setWatchStatus(_ status: WatchWorkoutStatus?) {
        if status != watchWorkout {
            withAnimation(.snappy) { watchWorkout = status }
        }
        if status == nil { takeoverProblem = nil }
    }

    // MARK: Take over a watch workout (#26)

    /// Asks the watch for its workout, builds it here and makes the phone the primary device, as
    /// if it had started here. The watch goes back to being a remote.
    func takeOver(context: ModelContext, session: WorkoutSession) {
        guard !takingOver else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else {
            takeoverProblem = "Can't reach your watch. Open LiftLog on it and try again."
            return
        }
        takingOver = true
        takeoverProblem = nil
        s.sendMessage(["takeover": true], replyHandler: { reply in
            let snap = WatchWorkoutSnapshot.decode(reply)
            Task { @MainActor in
                self.takingOver = false
                self.finishTakeOver(snap, context: context, session: session)
            }
        }, errorHandler: { _ in
            Task { @MainActor in
                self.takingOver = false
                self.takeoverProblem = "Can't reach your watch. Open LiftLog on it and try again."
            }
        })
    }

    /// The watch's answer: build its workout here and make it the phone's own, or say why not.
    func finishTakeOver(_ snap: WatchWorkoutSnapshot?, context: ModelContext, session: WorkoutSession) {
        guard let snap else {
            takeoverProblem = "The watch has no workout to hand over."
            withAnimation(.snappy) { watchWorkout = nil }
            return
        }
        let w = snap.apply(to: context)
        context.saveOrReport("this workout")
        session.adopt(w, restStartedAt: snap.restStartedAt, restEndsAt: snap.restEndsAt)
        withAnimation(.snappy) { watchWorkout = nil }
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

/// "Pull A running on watch · Make phone primary". Pinned above every tab while the watch runs a
/// workout of its own (#26). Inline, never a popup; the watch shows no prompt (Sai, Dec 7).
struct WatchWorkoutBar: View {
    @Environment(\.modelContext) private var context
    @Environment(WorkoutSession.self) private var session
    private let sync = PhoneSync.shared

    var body: some View {
        if !session.isActive, let w = sync.watchWorkout {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: "applewatch").foregroundStyle(Color.liftGreen)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(w.name) running on watch").font(.subheadline.weight(.semibold))
                        HStack(spacing: 4) {
                            Text(w.startedAt, style: .timer).monospacedDigit()
                            Text("· \(w.setsDone) \(w.setsDone == 1 ? "set" : "sets") logged there")
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Feedback.tap()
                        sync.takeOver(context: context, session: session)
                    } label: {
                        if sync.takingOver {
                            ProgressView().frame(minWidth: 120)
                        } else {
                            Text("Make phone primary").font(.footnote.weight(.semibold)).lineLimit(1)
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.liftGreen)
                    .foregroundStyle(.black)
                    .disabled(sync.takingOver)
                    .fixedSize()
                }
                if let problem = sync.takeoverProblem {
                    Text(problem).font(.caption).foregroundStyle(.orange)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Color.liftGreen.opacity(0.12))
            .transition(.move(edge: .top).combined(with: .opacity))
            .accessibilityElement(children: .contain)
        }
    }
}
