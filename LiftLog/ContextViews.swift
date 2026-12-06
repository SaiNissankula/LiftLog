import Charts
import SwiftData
import SwiftUI

/// The right pane. Picks its own view from the workout state; you glance, you don't navigate.
/// Swipe sideways to pin another view; the next tick releases the pin.
struct ContextPane: View {
    @Environment(WorkoutSession.self) private var session
    let wide: Bool
    /// Large type and ring. False when the pane shares its height with the dashboard.
    var big: Bool? = nil
    private var roomy: Bool { big ?? wide }

    var body: some View {
        VStack(spacing: 0) {
            if showRestHeader { RestHeader() }
            ScrollView {
                content
                    .padding(roomy ? 24 : 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(contentKey)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: 14)),
                        removal: .opacity))
            }
            .animation(.snappy(duration: 0.2), value: contentKey)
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
        let all: [PanePin?] = [nil] + PanePin.available
        let i = all.firstIndex(of: session.pin) ?? 0
        let n = (i + (forward ? 1 : all.count - 1)) % all.count
        session.pin = all[n]
    }

    /// Big pill buttons, inset from the bottom edge: easy to hit mid-set.
    private var pinDots: some View {
        HStack(spacing: 6) {
            ForEach(Array(([nil] + PanePin.available.map { Optional($0) }).enumerated()), id: \.offset) { _, p in
                let on = session.pin == p
                Button {
                    Feedback.select()
                    session.pin = p
                } label: {
                    Text(p?.title ?? "Auto")
                        .font(.subheadline.weight(on ? .bold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(on ? Color.liftGreen.opacity(0.3) : Color.primary.opacity(0.06), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .foregroundStyle(on ? .primary : .secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 20)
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
            case .plates: LoadCard(we: we, big: true, fallback: true)
            case .lastSession: LastSessionCard(we: we)
            case .trend: TrendCard(exercise: we.exercise, highlight: we.workout)
            }
        } else {
            switch session.pane {
            case .idle:
                ContentUnavailableView("No exercise yet", systemImage: "dumbbell",
                                       description: Text("Add an exercise on the left to start."))
            case .preSet(let we): PreSetView(we: we, wide: roomy)
            case .resting(let we): RestingView(we: we, wide: roomy, split: wide && !roomy)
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
                Text(session.restTitle).font(.caption.weight(.heavy)).foregroundStyle(session.restTint)
                Text(timerInterval: start...end, countsDown: true)
                    .font(.title3.weight(.bold).monospacedDigit())
                Spacer()
                HStack(spacing: 8) {
                    Button("−15") { session.adjustRest(by: -15) }
                    Button("+15") { session.adjustRest(by: 15) }
                    Button("Skip") { session.skipRest() }
                }
                .lineLimit(1)
                .fixedSize()
            }
            .buttonStyle(GymButtonStyle(height: 44))
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(session.restTint.opacity(0.12))
        }
    }
}

struct RestingView: View {
    @Environment(WorkoutSession.self) private var session
    let we: WorkoutExercise
    let wide: Bool
    /// Sharing the right pane with the dashboard: ring beside the controls, so the next set
    /// and plates stay on screen.
    var split = false

    var body: some View {
        if split, let start = session.restStartedAt, let end = session.restEndsAt {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(spacing: 6) {
                        ring(start, end, font: 44).frame(width: 150, height: 150)
                        if session.sideRest { switchLabel }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        if let s = we.nextOpenSet { NextSetSummary(we: we, set: s, big: false) }
                        HStack(spacing: 8) {
                            Button("−15s") { session.adjustRest(by: -15) }
                            Button("+15s") { session.adjustRest(by: 15) }
                            Button("Skip") { session.skipRest() }
                        }
                        .buttonStyle(GymButtonStyle())
                        .lineLimit(1)
                        .fixedSize()
                    }
                }
                if we.nextOpenSet != nil { LoadCard(we: we, big: false) }
            }
        } else {
            stacked
        }
    }

    private var switchLabel: some View {
        Label("Switch sides", systemImage: "arrow.left.arrow.right")
            .font(.headline)
            .foregroundStyle(.orange)
    }

    private func ring(_ start: Date, _ end: Date, font: CGFloat) -> some View {
        ZStack {
            TimelineView(.animation(minimumInterval: 0.25)) { ctx in
                let total = end.timeIntervalSince(start)
                let left = max(0, end.timeIntervalSince(ctx.date))
                Circle()
                    .trim(from: 0, to: total > 0 ? left / total : 0)
                    .stroke(session.restTint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            Circle().stroke(session.restTint.opacity(0.15), lineWidth: 10)
            Text(timerInterval: start...end, countsDown: true)
                .font(.system(size: font, weight: .bold, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .padding(18)
        }
    }

    private var stacked: some View {
        VStack(alignment: .center, spacing: wide ? 24 : 16) {
            if let start = session.restStartedAt, let end = session.restEndsAt {
                ZStack {
                    TimelineView(.animation(minimumInterval: 0.25)) { ctx in
                        let total = end.timeIntervalSince(start)
                        let left = max(0, end.timeIntervalSince(ctx.date))
                        Circle()
                            .trim(from: 0, to: total > 0 ? left / total : 0)
                            .stroke(session.restTint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                    Circle().stroke(session.restTint.opacity(0.15), lineWidth: 10)
                    Text(timerInterval: start...end, countsDown: true)
                        .font(.system(size: wide ? 88 : 64, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .padding(24)
                }
                .frame(maxWidth: wide ? 320 : 240)
                .frame(maxWidth: .infinity)
                if session.sideRest { switchLabel }

                HStack(spacing: 12) {
                    Button("−15s") { session.adjustRest(by: -15) }
                    Button("+15s") { session.adjustRest(by: 15) }
                    Button("Skip") { session.skipRest() }
                }
                .buttonStyle(GymButtonStyle())
            } else {
                Text("Rest done").font(.title.bold())
            }

            if let s = we.nextOpenSet {
                NextSetSummary(we: we, set: s, big: false)
                LoadCard(we: we, big: false)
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
            Text("\(we.name) · \(we.workingNumber(of: set).map { "set \($0)" } ?? "warmup")\(set.sideSuffix)")
                .font(big ? .title3.weight(.semibold) : .headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Units.format(set.weight))
                    .font(.system(size: big ? 72 : 44, weight: .bold, design: .rounded))
                Text(Units.symbol).font(.title3).foregroundStyle(.secondary)
                Text("× " + (set.isDistance ? Units.format(set.distance) : "\(set.reps)"))
                    .font(.system(size: big ? 56 : 36, weight: .bold, design: .rounded))
                if set.isDistance { Text(Units.distanceSymbol).font(.title3).foregroundStyle(.secondary) }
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
            #if !APPCLIP
            // The App Clip keeps no history (#97).
            LastSessionCard(we: we)
            #endif
            LoadCard(we: we, big: false)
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
                        Text((s.kind == .working ? "\(prev.workingNumber(of: s) ?? 0)" : s.kind.short) + (s.side?.rawValue ?? ""))
                            .frame(width: 30, alignment: .leading)
                            .foregroundStyle(s.kind == .warmup ? .orange : .secondary)
                        Text(s.label).font(.headline.monospacedDigit())
                        if let r = s.rpe { Text("@\(RPE.format(r))").font(.subheadline).foregroundStyle(.secondary) }
                        Spacer(minLength: 4)
                        if s.kind.counts, !s.isDistance {
                            Text("e1RM \(Units.format(s.e1RM.rounded()))")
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

// MARK: - Load

/// What to pick up for the next set: plates for barbells and plate-loaded machines, bells for
/// dumbbells and kettlebells, nothing for cables and machines with a pin.
struct LoadCard: View {
    let we: WorkoutExercise
    let big: Bool
    /// When pinned, say why there's nothing instead of showing an empty pane.
    var fallback = false

    var body: some View {
        if let ex = we.exercise, ex.usesPlates {
            PlateLoaderCard(we: we, big: big)
        } else if let ex = we.exercise, ex.usesHandWeights {
            HandWeightCard(we: we, exercise: ex, big: big)
        } else if let ex = we.exercise, ex.usesStack {
            StackCard(we: we, exercise: ex, big: big)
        } else if fallback {
            Text("\(we.name) is a bodyweight move. Nothing to load.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 14))
        }
    }
}

/// A pin-loaded weight stack, like on a cable or selectorized machine, pinned at the set's weight.
struct StackCard: View {
    let we: WorkoutExercise
    let exercise: Exercise
    let big: Bool

    private var weight: Double { we.nextOpenSet?.weight ?? we.orderedSets.last?.weight ?? 0 }
    private var step: Double { exercise.stackIncrement }
    /// Plate the pin goes in, counted from the top (1 = lightest).
    private var pinPlate: Int { WeightStack.pin(weight: weight, step: step).plate }
    private var extra: Double { WeightStack.pin(weight: weight, step: step).extra }

    var body: some View {
        let shown = big ? 14 : 9
        // Keep the pin visible: show a window of plates around it.
        let first = max(1, min(pinPlate - shown / 2, pinPlate - 1))
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Weight stack").font(.headline)
                Spacer()
                Text("Pin at \(Units.format(Double(pinPlate) * step))")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(Color.liftGreen)
            }
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 3) {
                    ForEach(first..<(first + shown), id: \.self) { n in
                        plate(n)
                    }
                }
                .frame(maxWidth: big ? 260 : 200)
                .padding(6)
                .background(Color.primary.opacity(0.08), in: .rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Units.format(weight))
                            .font(.system(size: big ? 48 : 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .minimumScaleFactor(0.6)
                        Text(Units.symbol).foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    if weight > 0, extra > 0.01 {
                        Text("+ \(Units.format(extra)) add-on")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.orange)
                    }
                    Text("\(Units.format(step)) \(Units.symbol) plates")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Weight stack, pin at \(Units.format(Double(pinPlate) * step)) \(Units.symbol)")
    }

    private func plate(_ n: Int) -> some View {
        let lifted = n <= pinPlate && weight > 0
        let isPin = n == pinPlate && weight > 0
        return HStack(spacing: 6) {
            Text(Units.format(Double(n) * step))
                .font(.caption2.weight(isPin ? .heavy : .medium).monospacedDigit())
                .foregroundStyle(isPin ? Color.black : .secondary)
                .frame(width: 34, alignment: .trailing)
            RoundedRectangle(cornerRadius: 3)
                .fill(lifted ? Color.liftGreen.opacity(isPin ? 1 : 0.45) : Color.gray.opacity(0.35))
                .frame(height: big ? 14 : 10)
                .overlay(alignment: .trailing) {
                    if isPin {
                        Capsule().fill(Color.primary)
                            .frame(width: big ? 34 : 26, height: big ? 6 : 5)
                            .offset(x: big ? 20 : 16)
                    }
                }
        }
        .padding(.horizontal, 2)
        .background(isPin ? Color.liftGreen.opacity(0.35) : .clear, in: .rect(cornerRadius: 4))
    }
}

/// One or two dumbbells or kettlebells with the weight on them.
struct HandWeightCard: View {
    let we: WorkoutExercise
    let exercise: Exercise
    let big: Bool

    private var weight: Double { we.nextOpenSet?.weight ?? we.orderedSets.last?.weight ?? 0 }
    private var pair: Bool { exercise.bells == 2 }
    private var noun: String { exercise.equipment == .kettlebell ? "kettlebell" : "dumbbell" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(pair ? "Grab a pair" : "Grab one").font(.headline)
            HStack(spacing: big ? 24 : 16) {
                bell
                if pair { bell }
            }
            .frame(maxWidth: .infinity)
            .frame(height: big ? 120 : 84)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.tertiarySystemFill).opacity(0.6), in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .combine)
    }

    private var caption: String {
        let w = "\(Units.format(weight)) \(Units.symbol)"
        return pair ? "Two \(w) \(noun)s, \(Units.format(weight * 2)) \(Units.symbol) in hand. Volume counts both."
                    : exercise.unilateral ? "One \(w) \(noun). Left and right are logged as one set."
                    : "One \(w) \(noun). Volume counts it once."
    }

    @ViewBuilder private var bell: some View {
        let label = Text(Units.format(weight))
            .font(.system(size: big ? 30 : 22, weight: .bold, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.5)
            .foregroundStyle(.black)
        if exercise.equipment == .kettlebell {
            KettlebellShape(size: big ? 110 : 78, label: label)
        } else {
            DumbbellShape(size: big ? 150 : 110, label: label)
        }
    }
}

private struct DumbbellShape<Label: View>: View {
    let size: CGFloat
    let label: Label

    var body: some View {
        HStack(spacing: 0) {
            RoundedRectangle(cornerRadius: size * 0.06).fill(Color.gray)
                .frame(width: size * 0.16, height: size * 0.46)
            RoundedRectangle(cornerRadius: size * 0.04).fill(Color.gray)
                .frame(width: size * 0.06, height: size * 0.36)
            ZStack {
                Capsule().fill(Color.liftGreen).frame(width: size * 0.48, height: size * 0.26)
                label.padding(.horizontal, 4)
            }
            RoundedRectangle(cornerRadius: size * 0.04).fill(Color.gray)
                .frame(width: size * 0.06, height: size * 0.36)
            RoundedRectangle(cornerRadius: size * 0.06).fill(Color.gray)
                .frame(width: size * 0.16, height: size * 0.46)
        }
        .frame(width: size)
    }
}

private struct KettlebellShape<Label: View>: View {
    let size: CGFloat
    let label: Label

    var body: some View {
        VStack(spacing: -size * 0.2) {
            RoundedRectangle(cornerRadius: size * 0.2)
                .stroke(Color.gray, lineWidth: size * 0.09)
                .frame(width: size * 0.56, height: size * 0.42)
                .mask(alignment: .top) { Rectangle().frame(height: size * 0.3) }
            ZStack {
                Circle().fill(Color.liftGreen)
                label.padding(size * 0.14)
            }
            .frame(width: size * 0.78, height: size * 0.78)
        }
        .frame(width: size)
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
                if done.exercise?.tracking == .distance {
                    let top = done.completedSets.filter { $0.kind.counts }.max { $0.weight * $0.distance < $1.weight * $1.distance }
                    Text("\(done.completedSetCount) sets · best \(top?.fullLabel ?? "–")")
                        .foregroundStyle(.secondary)
                } else {
                    let best = done.completedSets.filter { $0.kind.counts }.map(\.e1RM).max() ?? 0
                    Text("\(done.completedSetCount) sets · best e1RM \(Units.format(best.rounded())) \(Units.symbol)")
                    .foregroundStyle(.secondary)
                }
            }
            if let next {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Next").font(.caption.weight(.heavy)).foregroundStyle(Color.liftGreen)
                    Text(next.name).font(.largeTitle.bold())
                    if let s = next.nextOpenSet {
                        Text(s.fullLabel).font(.title2.monospacedDigit())
                    }
                    let first = next.orderedSets.first { $0.kind != .warmup }
                    let hasWarmups = next.orderedSets.contains { $0.kind == .warmup }
                    if let w = first?.weight, w > 0, !hasWarmups, next.exercise?.unilateral != true,
                       next.exercise?.tracking == .reps,
                       next.exercise?.equipment == .barbell || next.exercise?.usesHandWeights == true {
                        let ramp = Lift.warmupRamp(to: w, bar: next.exercise?.barWeight ?? 0,
                                                   step: Units.current.smallestJump)
                        if !ramp.isEmpty {
                            Text("Warmup: " + ramp.map { "\(Units.format($0.weight))×\($0.reps)" }.joined(separator: ", "))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Button("Add warmup sets") { session.addWarmups(to: next) }
                                .buttonStyle(GymButtonStyle())
                        }
                    }
                    Button {
                        session.startNext(next)
                    } label: {
                        Text("Start \(next.name)").frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(GymButtonStyle(prominent: true))
                }
            } else {
                Text("That's every exercise.").font(.title3)
                Button {
                    session.finish()
                } label: {
                    Text("Finish workout").frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(GymButtonStyle(prominent: true))
            }
            #if !APPCLIP
            TrendCard(exercise: done.exercise, highlight: done.workout)
            #endif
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
        let carry = ex.tracking == .distance
        let sessions = (ex.workoutExercises ?? []).filter { $0.workout?.endedAt != nil || $0.workout === highlight }
        return sessions.compactMap { we in
            guard let d = we.workout?.startedAt else { return nil }
            let counted = we.completedSets.filter { $0.kind.counts }
            let best = (carry ? counted.map(\.weight) : counted.map(\.e1RM)).max() ?? 0
            return best > 0 ? Point(date: d, e1RM: best.rounded(), isToday: we.workout === highlight) : nil
        }
        .sorted { $0.date < $1.date }
        .suffix(12)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(exercise?.name ?? "") \(exercise?.tracking == .distance ? "heaviest carry" : "e1RM")").font(.headline)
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
                    stat("Sets", "\(w.ordered.reduce(0) { $0 + $1.completedSetCount })")
                    stat("Volume", "\(Units.format(w.volume.rounded())) \(Units.symbol)")
                }
                let prs = w.prs
                if !prs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("PRs").font(.headline)
                        ForEach(prs) { r in
                            Label("\(r.exercise?.name ?? ""): \(r.kind.label) \(r.valueText)",
                                  systemImage: "trophy.fill")
                                .labelStyle(TrophyLabel())
                        }
                    }
                }
                #if APPCLIP
                ExerciseBests(workout: w)
                #else
                MuscleVolume(workout: w)
                ProgramEndEarly(workout: w)
                #endif
                VStack(spacing: 10) {
                    Button {
                        session.save()
                    } label: {
                        Text("Save workout").frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(GymButtonStyle(prominent: true))
                    Button("Keep training") { session.keepTraining() }
                        .buttonStyle(GymButtonStyle())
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
            let n = we.completedSetCount
            guard n > 0 else { continue }
            counts[we.exercise?.primaryMuscle ?? "Other", default: 0] += n
        }
        return counts.sorted { $0.value > $1.value }
    }
}

/// Each exercise's best set, for the App Clip's summary (#97).
struct ExerciseBests: View {
    let workout: Workout

    var body: some View {
        let rows = workout.ordered.filter { $0.completedSetCount > 0 }
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Best sets").font(.headline)
                ForEach(rows) { we in
                    let best = we.completedSets.filter { $0.kind.counts }.max { $0.score < $1.score }
                    HStack {
                        Text(we.name).lineLimit(1)
                        Spacer(minLength: 8)
                        Text("\(we.completedSetCount) sets · \(best?.fullLabel ?? "–")")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                }
            }
        }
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

// MARK: - Session dashboard

/// The whole workout at a glance: sets done of planned, elapsed time, volume, each exercise's
/// progress and which muscles have been worked. Top of the right pane when wide; folded into
/// the strip (and the top of the expanded strip) in one column.
struct SessionDashboard: View {
    @Environment(WorkoutSession.self) private var session
    var compact = false

    struct MuscleRow: Identifiable {
        let muscle: String
        var done: Int
        var planned: Int
        var id: String { muscle }
    }

    var body: some View {
        if let w = session.workout {
            let p = WorkoutProgress(w)
            VStack(alignment: .leading, spacing: compact ? 10 : 14) {
                HStack(alignment: .center, spacing: compact ? 14 : 20) {
                    ProgressRing(fraction: p.fraction, label: "\(p.done)/\(p.planned)", size: compact ? 54 : 76)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Time").font(.caption).foregroundStyle(.secondary)
                        Text(timerInterval: w.startedAt...Date.distantFuture, countsDown: false)
                            .font((compact ? Font.title3 : .title2).bold().monospacedDigit())
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Volume").font(.caption).foregroundStyle(.secondary)
                        Text("\(Units.format(w.volume.rounded())) \(Units.symbol)")
                            .font((compact ? Font.title3 : .title2).bold().monospacedDigit())
                            .contentTransition(.numericText())
                    }
                    Spacer(minLength: 0)
                }
                if !compact { exerciseTrack(w) }
                muscles(p.muscles)
            }
            .animation(.snappy(duration: 0.22), value: p.done)
            #if !APPCLIP
            .onAppear { NowPlaying.shared.start() }
            #endif
        }
    }

    /// One segment per exercise: filled for done sets, outlined for the current one.
    private func exerciseTrack(_ w: Workout) -> some View {
        HStack(spacing: 4) {
            ForEach(w.ordered) { we in
                let sets = we.orderedSets.filter { $0.kind != .warmup }
                let done = sets.filter(\.isCompleted).count
                let isCurrent = we === session.current
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.1))
                        Capsule().fill(Color.liftGreen)
                            .frame(width: sets.isEmpty ? 0 : g.size.width * CGFloat(done) / CGFloat(sets.count))
                    }
                    .overlay(Capsule().stroke(isCurrent ? Color.liftGreen : .clear, lineWidth: 1.5))
                }
                .frame(height: 8)
                .frame(maxWidth: .infinity)
                .layoutPriority(Double(max(sets.count, 1)))
                .accessibilityLabel("\(we.name): \(done) of \(sets.count) sets")
            }
        }
    }

    @ViewBuilder private func muscles(_ rows: [MuscleRow]) -> some View {
        if !rows.isEmpty {
            let top = rows.prefix(compact ? 3 : 5)
            let maxSets = max(top.map(\.planned).max() ?? 1, 1)
            VStack(alignment: .leading, spacing: compact ? 4 : 6) {
                if !compact { Text("Muscles so far").font(.caption.weight(.heavy)).foregroundStyle(.secondary) }
                ForEach(top) { r in
                    HStack(spacing: 8) {
                        Text(r.muscle).font(.caption).frame(width: 78, alignment: .leading)
                        GeometryReader { g in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.liftGreen.opacity(0.18))
                                    .frame(width: g.size.width * CGFloat(r.planned) / CGFloat(maxSets))
                                Capsule().fill(Color.liftGreen)
                                    .frame(width: g.size.width * CGFloat(r.done) / CGFloat(maxSets))
                            }
                        }
                        .frame(height: 8)
                        Text("\(r.done)/\(r.planned)").font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                    }
                }
            }
        }
    }
}

/// Counts for the dashboard and the strip.
struct WorkoutProgress {
    var done = 0
    var planned = 0
    var muscles: [SessionDashboard.MuscleRow] = []
    var fraction: Double { planned == 0 ? 0 : Double(done) / Double(planned) }

    init(_ w: Workout) {
        var byMuscle: [String: SessionDashboard.MuscleRow] = [:]
        var order: [String] = []
        for we in w.ordered {
            let sets = we.orderedSets.filter { $0.kind.counts && $0.isSetMarker }
            let d = sets.filter(\.isCompleted).count
            done += d
            planned += sets.count
            let m = we.exercise?.primaryMuscle ?? "Other"
            if byMuscle[m] == nil { order.append(m); byMuscle[m] = .init(muscle: m, done: 0, planned: 0) }
            byMuscle[m]?.done += d
            byMuscle[m]?.planned += sets.count
        }
        // Worked muscles first (most sets), then what's still to come in workout order.
        muscles = order.compactMap { byMuscle[$0] }
            .enumerated()
            .sorted { a, b in
                if (a.element.done > 0) != (b.element.done > 0) { return a.element.done > 0 }
                if a.element.done != b.element.done { return a.element.done > b.element.done }
                return a.offset < b.offset
            }
            .map(\.element)
    }
}

struct ProgressRing: View {
    let fraction: Double
    let label: String
    var size: CGFloat = 76

    var body: some View {
        ZStack {
            Circle().stroke(Color.liftGreen.opacity(0.18), lineWidth: size * 0.1)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(Color.liftGreen, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(label).font(.system(size: size * 0.24, weight: .bold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                Text("sets").font(.system(size: size * 0.14)).foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .animation(.snappy(duration: 0.22), value: fraction)
    }
}


/// Gym-sized buttons: at least 52pt tall, a capsule you can hit with sweaty hands,
/// and a quick press-down so the tap registers visually.
struct GymButtonStyle: ButtonStyle {
    var prominent = false
    var height: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.horizontal, 18)
            .frame(minHeight: height)
            .foregroundStyle(prominent ? Color.black : Color.liftGreen)
            .background(prominent ? Color.liftGreen : Color.liftGreen.opacity(0.18), in: .capsule)
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
