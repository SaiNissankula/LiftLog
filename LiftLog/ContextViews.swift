import Charts
import SwiftData
import SwiftUI

/// The right pane. Picks its own view from the workout state; you glance, you don't navigate.
/// Swipe sideways to pin another view; the next tick releases the pin.
struct ContextPane: View {
    @Environment(WorkoutSession.self) private var session
    let wide: Bool

    var body: some View {
        VStack(spacing: 0) {
            if showRestHeader { RestHeader() }
            ScrollView {
                content
                    .padding(wide ? 24 : 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(contentKey)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 14)),
                        removal: .opacity))
            }
            .animation(.smooth(duration: 0.3), value: contentKey)
            .scrollBounceBehavior(.basedOnSize)
            if session.pane != .summary { pinDots }
        }
        .overlay(alignment: .top) {
            if let b = session.prBanner, wide {
                PRBannerView(banner: b)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: session.prBanner)
        .animation(.snappy, value: session.pin)
        .contentShape(.rect)
        .simultaneousGesture(DragGesture(minimumDistance: 40).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) * 1.5 else { return }
            cyclePin(forward: v.translation.width < 0)
        })
    }

    private var contentKey: String {
        session.pin.map { "pin-\($0.rawValue)" } ?? session.pane.key
    }

    private var showRestHeader: Bool {
        guard session.restEndsAt != nil else { return false }
        if session.pin != nil { return true }
        if case .resting = session.pane { return false }
        return true
    }

    private func cyclePin(forward: Bool) {
        guard session.pane != .summary else { return }
        let all: [PanePin?] = [nil] + PanePin.allCases
        let i = all.firstIndex(of: session.pin) ?? 0
        let n = (i + (forward ? 1 : all.count - 1)) % all.count
        session.pin = all[n]
    }

    private var pinDots: some View {
        HStack(spacing: 8) {
            ForEach(Array(([nil] + PanePin.allCases.map { Optional($0) }).enumerated()), id: \.offset) { _, p in
                Button {
                    Feedback.select()
                    session.pin = p
                } label: {
                    Text(p?.title ?? "Auto")
                        .font(.caption2.weight(session.pin == p ? .bold : .regular))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(session.pin == p ? Color.liftGreen.opacity(0.25) : .clear, in: .capsule)
                }
                .buttonStyle(.plain)
                .foregroundStyle(session.pin == p ? .primary : .secondary)
            }
        }
        .padding(.vertical, 8)
    }

    /// The exercise the pane is about: the pane's own, else the current one.
    private var focusExercise: WorkoutExercise? {
        switch session.pane {
        case .preSet(let we), .resting(let we): return we
        case .exerciseDone(let done, let next): return next ?? done
        default: return session.current
        }
    }

    @ViewBuilder private var content: some View {
        if let pin = session.pin, let we = focusExercise {
            switch pin {
            case .plates: PlateLoaderCard(we: we, big: true)
            case .lastSession: LastSessionCard(we: we)
            case .trend: TrendCard(exercise: we.exercise, highlight: we.workout)
            }
        } else {
            switch session.pane {
            case .idle:
                ContentUnavailableView("No exercise yet", systemImage: "dumbbell",
                                       description: Text("Add an exercise on the left to start."))
            case .preSet(let we): PreSetView(we: we, wide: wide)
            case .resting(let we): RestingView(we: we, wide: wide)
            case .exerciseDone(let done, let next): ExerciseDoneView(done: done, next: next)
            case .summary: SummaryView()
            }
        }
    }
}

// MARK: - Rest

struct RestHeader: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        if let start = session.restStartedAt, let end = session.restEndsAt {
            HStack {
                Text("REST").font(.caption.weight(.heavy)).foregroundStyle(Color.liftGreen)
                Text(timerInterval: start...end, countsDown: true)
                    .font(.title3.weight(.bold).monospacedDigit())
                Spacer()
                Button("−15") { session.adjustRest(by: -15) }
                Button("+15") { session.adjustRest(by: 15) }
                Button("Skip") { session.skipRest() }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.liftGreen.opacity(0.12))
        }
    }
}

struct RestingView: View {
    @Environment(WorkoutSession.self) private var session
    let we: WorkoutExercise
    let wide: Bool

    var body: some View {
        VStack(alignment: .center, spacing: wide ? 24 : 16) {
            if let start = session.restStartedAt, let end = session.restEndsAt {
                ZStack {
                    TimelineView(.animation(minimumInterval: 0.25)) { ctx in
                        let total = end.timeIntervalSince(start)
                        let left = max(0, end.timeIntervalSince(ctx.date))
                        Circle()
                            .trim(from: 0, to: total > 0 ? left / total : 0)
                            .stroke(Color.liftGreen, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Circle().stroke(Color.liftGreen.opacity(0.15), lineWidth: 10)
                    Text(timerInterval: start...end, countsDown: true)
                        .font(.system(size: wide ? 88 : 64, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .padding(24)
                }
                .frame(maxWidth: wide ? 320 : 240)
                .frame(maxWidth: .infinity)

                HStack(spacing: 12) {
                    Button("−15s") { session.adjustRest(by: -15) }
                    Button("+15s") { session.adjustRest(by: 15) }
                    Button("Skip") { session.skipRest() }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            } else {
                Text("Rest done").font(.title.bold())
            }

            if let s = we.nextOpenSet {
                NextSetSummary(we: we, set: s, big: false)
                if let ex = we.exercise, ex.usesPlates {
                    PlateLoaderCard(we: we, big: false)
                }
            }
        }
    }
}

/// "Next: Bench · set 3 — 225 × 5 @ 8"
struct NextSetSummary: View {
    let we: WorkoutExercise
    let set: SetEntry
    let big: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(we.name) · \(we.workingNumber(of: set).map { "set \($0)" } ?? "warmup")")
                .font(big ? .title3.weight(.semibold) : .headline)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Units.format(set.weight))
                    .font(.system(size: big ? 72 : 44, weight: .bold, design: .rounded))
                Text(Units.symbol).font(.title3).foregroundStyle(.secondary)
                Text("× \(set.reps)")
                    .font(.system(size: big ? 56 : 36, weight: .bold, design: .rounded))
            }
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .lineLimit(1)
            if let t = we.targetLabel {
                Text("Target \(t)").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Before a set

struct PreSetView: View {
    let we: WorkoutExercise
    let wide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let s = we.nextOpenSet {
                NextSetSummary(we: we, set: s, big: wide)
            } else {
                Text(we.name).font(.largeTitle.bold())
                Text("All sets ticked. Add a set on the left, or move on.")
                    .foregroundStyle(.secondary)
            }
            if let cues = we.exercise?.cues, !cues.isEmpty {
                Label(cues, systemImage: "text.quote")
                    .font(.body)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 12))
            }
            LastSessionCard(we: we)
            if we.exercise?.usesPlates == true { PlateLoaderCard(we: we, big: false) }
        }
    }
}

struct LastSessionCard: View {
    let we: WorkoutExercise

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let prev = we.previousSession, let date = prev.workout?.startedAt {
                HStack {
                    Text("Last time").font(.headline)
                    Spacer()
                    Text(date, format: .relative(presentation: .named))
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(prev.orderedSets) { s in
                    HStack {
                        Text(s.kind == .working ? "\(prev.workingNumber(of: s) ?? 0)" : s.kind.short)
                            .frame(width: 22, alignment: .leading)
                            .foregroundStyle(s.kind == .warmup ? .orange : .secondary)
                        Text(s.label).font(.headline.monospacedDigit())
                        if let r = s.rpe { Text("@\(RPE.format(r))").font(.subheadline).foregroundStyle(.secondary) }
                        Spacer(minLength: 4)
                        if s.kind.counts {
                            Text("\(Units.format(s.e1RM.rounded()))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                }
                if let n = prev.notes.nilIfEmpty {
                    Text(n).font(.footnote).foregroundStyle(.secondary)
                }
            } else {
                Text("Last time").font(.headline)
                Text("First time logging \(we.name).").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 14))
    }
}

// MARK: - Plate loader

struct PlateLoaderCard: View {
    let we: WorkoutExercise
    let big: Bool
    @State private var override: Double?

    private var target: Double { override ?? we.nextOpenSet?.weight ?? we.orderedSets.last?.weight ?? 0 }
    private var bar: Double { we.exercise?.barWeight ?? Units.current.defaultBar }

    var body: some View {
        let load = PlateInventory.load(target: target, bar: bar)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Plates per side").font(.headline)
                Spacer()
                if big {
                    Stepper("", value: Binding(get: { target }, set: { override = $0 }),
                            in: 0...2000, step: Units.current.smallestJump)
                        .labelsHidden()
                }
            }
            if load.perSide.isEmpty {
                Text(target <= bar ? "Empty bar (\(Units.format(bar)) \(Units.symbol))" : "No plates fit")
                    .foregroundStyle(.secondary)
            } else {
                HStack(alignment: .center, spacing: 3) {
                    Rectangle().fill(.gray).frame(width: 24, height: 8)
                    ForEach(Array(load.perSide.enumerated()), id: \.offset) { _, p in
                        RoundedRectangle(cornerRadius: 3)
                            .fill(Color.plate(p))
                            .frame(width: big ? 18 : 12, height: plateHeight(p))
                    }
                    Rectangle().fill(.gray).frame(width: 16, height: 8)
                }
                .frame(height: big ? 120 : 76)
                Text(load.perSide.map(Units.format).joined(separator: " + "))
                    .font(big ? .title2.weight(.bold).monospacedDigit() : .headline.monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text("\(Units.format(load.achieved)) \(Units.symbol) on a \(Units.format(bar)) bar"
                 + (load.exact ? "" : " (closest to \(Units.format(target)))"))
                .font(.caption)
                .foregroundStyle(load.exact ? Color.secondary : Color.orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 14))
    }

    private func plateHeight(_ p: Double) -> CGFloat {
        let maxPlate = Units.current == .lb ? 45.0 : 25.0
        let h = 30 + 90 * min(1, p / maxPlate)
        return big ? h : h * 0.62
    }
}

// MARK: - Exercise done

struct ExerciseDoneView: View {
    @Environment(WorkoutSession.self) private var session
    let done: WorkoutExercise
    let next: WorkoutExercise?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(done.name) done").font(.title2.bold())
                let best = done.completedSets.filter { $0.kind.counts }.map(\.e1RM).max() ?? 0
                Text("\(done.completedSets.count) sets · best e1RM \(Units.format(best.rounded())) \(Units.symbol)")
                    .foregroundStyle(.secondary)
            }
            if let next {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Next").font(.caption.weight(.heavy)).foregroundStyle(Color.liftGreen)
                    Text(next.name).font(.largeTitle.bold())
                    if let s = next.nextOpenSet {
                        Text("\(s.label) \(Units.symbol)").font(.title2.monospacedDigit())
                    }
                    let first = next.orderedSets.first { $0.kind != .warmup }
                    let hasWarmups = next.orderedSets.contains { $0.kind == .warmup }
                    if let w = first?.weight, w > 0, !hasWarmups,
                       next.exercise?.equipment == .barbell || next.exercise?.equipment == .dumbbell {
                        let ramp = Lift.warmupRamp(to: w, bar: next.exercise?.barWeight ?? 0,
                                                   step: Units.current.smallestJump)
                        if !ramp.isEmpty {
                            Text("Warmup: " + ramp.map { "\(Units.format($0.weight))×\($0.reps)" }.joined(separator: ", "))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("Add warmup sets") { session.addWarmups(to: next) }
                                .buttonStyle(.bordered)
                        }
                    }
                    Button {
                        session.startNext(next)
                    } label: {
                        Text("Start \(next.name)").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                Text("That's every exercise.").font(.title3)
                Button {
                    session.finish()
                } label: {
                    Text("Finish workout").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
            }
            TrendCard(exercise: done.exercise, highlight: done.workout)
        }
    }
}

struct TrendCard: View {
    let exercise: Exercise?
    let highlight: Workout?

    private struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let e1RM: Double
        let isToday: Bool
    }

    private var points: [Point] {
        guard let ex = exercise else { return [] }
        let sessions = (ex.workoutExercises ?? []).filter { $0.workout?.endedAt != nil || $0.workout === highlight }
        return sessions.compactMap { we in
            guard let d = we.workout?.startedAt else { return nil }
            let best = we.completedSets.filter { $0.kind.counts }.map(\.e1RM).max() ?? 0
            return best > 0 ? Point(date: d, e1RM: best.rounded(), isToday: we.workout === highlight) : nil
        }
        .sorted { $0.date < $1.date }
        .suffix(12)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(exercise?.name ?? "") e1RM").font(.headline)
            if points.count < 2 {
                Text("Trend appears after two sessions.").foregroundStyle(.secondary)
            } else {
                Chart(points) { p in
                    LineMark(x: .value("Date", p.date), y: .value("e1RM", p.e1RM))
                        .foregroundStyle(Color.liftGreen)
                    PointMark(x: .value("Date", p.date), y: .value("e1RM", p.e1RM))
                        .foregroundStyle(p.isToday ? Color.yellow : Color.liftGreen)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 160)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 14))
    }
}

// MARK: - Summary

struct SummaryView: View {
    @Environment(WorkoutSession.self) private var session
    @State private var confirmDiscard = false

    var body: some View {
        if let w = session.workout {
            VStack(alignment: .leading, spacing: 18) {
                Text(w.name).font(.largeTitle.bold())
                HStack(spacing: 24) {
                    stat("Time", w.duration.clock)
                    stat("Sets", "\(w.completedSets.filter { $0.kind.counts }.count)")
                    stat("Volume", "\(Units.format(w.volume.rounded())) \(Units.symbol)")
                }
                let prs = w.prs
                if !prs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PRs").font(.headline)
                        ForEach(prs) { r in
                            Label("\(r.exercise?.name ?? ""): \(r.kind.label) \(Units.format(r.value.rounded())) \(Units.symbol)",
                                  systemImage: "trophy.fill")
                                .labelStyle(TrophyLabel())
                        }
                    }
                }
                MuscleVolume(workout: w)
                VStack(spacing: 10) {
                    Button {
                        session.save()
                    } label: {
                        Text("Save workout").frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Keep training") { session.keepTraining() }
                        .buttonStyle(.bordered)
                    Button("Discard", role: .destructive) { confirmDiscard = true }
                        .font(.footnote)
                }
                .frame(maxWidth: .infinity)
            }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard workout", role: .destructive) { session.discard() }
            }
        }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold().monospacedDigit())
        }
    }
}

struct TrophyLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.icon.foregroundStyle(.yellow)
            configuration.title
        }
    }
}

struct MuscleVolume: View {
    let workout: Workout

    var body: some View {
        let rows = volumeByMuscle()
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Working sets by muscle").font(.headline)
                let maxSets = rows.map(\.1).max() ?? 1
                ForEach(rows, id: \.0) { muscle, sets in
                    HStack {
                        Text(muscle).frame(width: 100, alignment: .leading)
                        GeometryReader { g in
                            Capsule().fill(Color.liftGreen.opacity(0.7))
                                .frame(width: g.size.width * CGFloat(sets) / CGFloat(maxSets))
                        }
                        .frame(height: 10)
                        Text("\(sets)").monospacedDigit().frame(width: 28, alignment: .trailing)
                    }
                    .font(.subheadline)
                }
            }
        }
    }

    private func volumeByMuscle() -> [(String, Int)] {
        var counts: [String: Int] = [:]
        for we in workout.ordered {
            let n = we.completedSets.filter { $0.kind.counts }.count
            guard n > 0 else { continue }
            counts[we.exercise?.primaryMuscle ?? "Other", default: 0] += n
        }
        return counts.sorted { $0.value > $1.value }
    }
}

struct PRBannerView: View {
    let banner: PRBanner

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "trophy.fill").foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 0) {
                Text("PR · \(banner.exercise)").font(.subheadline.weight(.bold))
                Text(banner.lines.joined(separator: " · ")).font(.caption)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.thickMaterial, in: .capsule)
        .shadow(radius: 6)
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
