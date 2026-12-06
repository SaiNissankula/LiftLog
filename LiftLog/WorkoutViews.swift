import SwiftData
import SwiftUI

/// The workout screen. Wider than tall (Duo open, held wide) gets two panes split at the fold:
/// log on the left, context on the right. Taller than wide (closed passport, or open held tall)
/// gets one column with the context strip on top. The log keeps its place in the view tree
/// in both, so folding mid-set keeps scroll position and the field you are typing in.
struct WorkoutView: View {
    @Environment(WorkoutSession.self) private var session
    @Environment(\.horizontalSizeClass) private var hSize
    /// Share of the right pane's height given to the dashboard.
    @AppStorage("dashboardShare") private var dashboardShare = 0.4

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height * 1.05 && hSize == .regular
            let split = splitX(geo, wide: wide)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if !wide {
                        ContextStrip()
                    }
                    LogPane(wide: wide)
                }
                .frame(width: wide ? split.left : geo.size.width)
                .overlay(alignment: .top) {
                    if !wide && session.contextExpanded {
                        ContextOverlay()
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                }

                if wide {
                    Color.clear.frame(width: split.gap)
                    Group {
                        if session.picking {
                            pickerPane
                        } else if session.pane == .summary {
                            ContextPane(wide: true)
                        } else {
                            dashboardAndContext(geo)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.secondarySystemBackground))
                }
            }
            .animation(.snappy, value: session.contextExpanded)
            .animation(.snappy, value: session.picking)
            #if !APPCLIP
            // One column: the picker is a full-height sheet. Wide: it lives in the right pane.
            .sheet(isPresented: Binding(get: { session.picking && !wide },
                                        set: { if !$0 { session.picking = false } })) {
                ExercisePicker(onClose: { session.picking = false }) { session.add(exercises: $0) }
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            #endif
        }
    }

    /// The exercise picker in the right pane. The App Clip runs one routine as shared: no picker (#97).
    @ViewBuilder private var pickerPane: some View {
        #if !APPCLIP
        ExercisePicker(onClose: { session.picking = false }) { session.add(exercises: $0) }
            .transition(.move(edge: .trailing).combined(with: .opacity))
        #endif
    }

    /// Top: the whole workout. Bottom: whatever this moment needs.
    private func dashboardAndContext(_ geo: GeometryProxy) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                // With music playing, the dashboard tightens so both fit in 40%.
                VStack(spacing: 10) {
                    #if APPCLIP
                    SessionDashboard()
                    #else
                    SessionDashboard(compact: NowPlaying.shared.hasTrack)
                    MusicCard()
                    #endif
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: geo.size.height * dashboardShare)
            Divider()
            ContextPane(wide: true, big: false)
        }
        .transition(.opacity)
    }

    /// Splits at the fold when the system reports one (`.division`), else in the middle.
    private func splitX(_ geo: GeometryProxy, wide: Bool) -> (left: CGFloat, gap: CGFloat) {
        guard wide else { return (geo.size.width, 0) }
        let regions = geo.reservedRegions(kind: .division, options: .includeInactive)
        if let fold = regions.first(where: { $0.frame.height > $0.frame.width }), fold.frame.minX > 100 {
            return (fold.frame.minX, max(fold.frame.width, 1))
        }
        return (geo.size.width / 2, 1)
    }
}

// MARK: - Left pane: the log

struct LogPane: View {
    @Environment(WorkoutSession.self) private var session
    #if !APPCLIP
    @Environment(ProgramInbox.self) private var inbox: ProgramInbox?
    #endif
    let wide: Bool
    @State private var confirmDiscard = false

    var body: some View {
        if let workout = session.workout {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 14) {
                        #if !APPCLIP
                        if let notice = inbox?.midWorkoutNotice {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.liftGreen)
                                Text(notice)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 4)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 10))
                            .onTapGesture { inbox?.dismissMidWorkoutNotice() }
                        }
                        #endif
                        header(workout)
                        ForEach(workout.ordered) { we in
                            ExerciseCard(we: we, isCurrent: session.current === we)
                                .id(we.persistentModelID)
                                .transition(.opacity.combined(with: .move(edge: .bottom)))
                        }
                        #if !APPCLIP
                        Button {
                            Feedback.tap()
                            session.picking = true
                        } label: {
                            Label("Add exercise", systemImage: "plus")
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.bordered)
                        #endif
                        Button("Discard workout", role: .destructive) { confirmDiscard = true }
                            .font(.footnote)
                            .padding(.top, 8)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)
                .animation(.snappy(duration: 0.2), value: workout.ordered.count)
                // Open on the exercise Tick points at, not the top of the log (F16).
                .onAppear {
                    if let id = session.current?.persistentModelID { proxy.scrollTo(id, anchor: .top) }
                }
                .onChange(of: session.current?.persistentModelID) { _, id in
                    guard let id else { return }
                    withAnimation(.snappy(duration: 0.22)) { proxy.scrollTo(id, anchor: .top) }
                }
                .onChange(of: session.reveal) { _, id in
                    guard let id else { return }
                    Task {
                        try? await Task.sleep(for: .milliseconds(200))
                        withAnimation(.snappy(duration: 0.22)) { proxy.scrollTo(id, anchor: .top) }
                        session.reveal = nil
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                BottomBar()
            }
            .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
                Button("Discard workout", role: .destructive) { session.discard() }
            }
        }
    }

    private func header(_ w: Workout) -> some View {
        @Bindable var w = w
        return HStack(alignment: .firstTextBaseline) {
            TextField("Workout name", text: $w.name)
                .font(.title2.weight(.bold))
            Spacer()
            Text(w.startedAt, style: .timer)
                .font(.headline.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
    }
}

/// Primary actions live bottom-left in every layout, so the thumb finds Tick without looking.
struct BottomBar: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        HStack(spacing: 10) {
            if let set = session.tickTarget, let we = set.workoutExercise {
                // Off screen, the button only brings the set into view; it never logs blind (F16).
                let inView = session.tickTargetInView
                Button {
                    session.tickButtonPress()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: inView ? "checkmark" : "arrow.up.and.down.text.horizontal")
                            .font(.title3.weight(.bold))
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(inView ? "Tick" : "Go to") \(setName(set, we))")
                                .font(.subheadline.weight(.bold))
                            Text(inView ? "\(set.label) · \(we.name)" : we.name)
                                .font(.caption)
                                .lineLimit(1)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minWidth: 150, alignment: .leading)
                }
                .buttonStyle(.borderedProminent)
                .tint(.liftGreen)
                .foregroundStyle(.black)
            } else {
                #if APPCLIP
                // Every set ticked: Finish is the one thing left.
                Label("All sets ticked", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.liftGreen)
                #else
                Button { Feedback.tap(); session.picking = true } label: {
                    Label("Add exercise", systemImage: "plus")
                        .padding(.vertical, 10)
                }
                .buttonStyle(.borderedProminent)
                #endif
            }
            Spacer(minLength: 4)
            #if !APPCLIP
            Button { Feedback.tap(); session.picking = true } label: {
                Image(systemName: "plus").padding(6)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Add exercise")
            #endif
            Button("Finish") { Feedback.tap(); session.finish() }
                .buttonStyle(.bordered)
                .fontWeight(.semibold)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private func setName(_ s: SetEntry, _ we: WorkoutExercise) -> String {
        if let n = we.workingNumber(of: s) { return "set \(n)" + (s.side.map { " \($0.rawValue)" } ?? "") }
        return "warmup"
    }
}

// MARK: - Exercise card

struct ExerciseCard: View {
    @Environment(WorkoutSession.self) private var session
    let we: WorkoutExercise
    let isCurrent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if we.supersetGroup != nil {
                    Text("SS")
                        .font(.caption2.weight(.heavy))
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Color.orange.opacity(0.25), in: .capsule)
                }
                Text(we.name)
                    .font(.headline)
                    .foregroundStyle(isCurrent ? Color.liftGreen : .primary)
                if let t = we.targetLabel {
                    Text(t).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(we.restSeconds / 60):\(String(format: "%02d", we.restSeconds % 60))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                menu
            }
            SetHeaderRow(exercise: we.exercise)
            ForEach(we.orderedSets) { s in
                SetRow(set: s, we: we)
            }
            Button {
                Feedback.tap()
                session.addSet(to: we)
                session.editing(we)
            } label: {
                Label("Add set", systemImage: "plus")
                    .font(.subheadline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderless)
        }
        .padding(10)
        .background(Color(.secondarySystemBackground).opacity(0.6), in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .stroke(isCurrent ? Color.liftGreen.opacity(0.6) : .clear, lineWidth: 1.5)
        }
    }

    private var menu: some View {
        Menu {
            Button("Add warmup sets", systemImage: "flame") {
                session.addWarmups(to: we)
                session.editing(we)
            }
            Menu("Rest time", systemImage: "timer") {
                // This workout only (#87). The default changes only from "Make … the default".
                Section("This workout") {
                    ForEach([60, 90, 120, 150, 180, 240, 300], id: \.self) { s in
                        Button { session.setRest(s, for: we) } label: {
                            if we.restSeconds == s { Label(clock(s), systemImage: "checkmark") } else { Text(clock(s)) }
                        }
                    }
                }
                if let ex = we.exercise, ex.defaultRestSeconds != we.restSeconds {
                    Button("Make \(clock(we.restSeconds)) the default", systemImage: "pin") {
                        session.setRest(we.restSeconds, for: we, makeDefault: true)
                    }
                }
            }
            #if !APPCLIP
            // The App Clip runs the routine as shared: no supersets, reordering or removing (#97).
            Button(we.supersetGroup == nil ? "Superset with next" : "Remove superset",
                   systemImage: "link") { session.toggleSuperset(we) }
            Button("Move up", systemImage: "arrow.up") { session.move(we, by: -1) }
            Button("Move down", systemImage: "arrow.down") { session.move(we, by: 1) }
            Button("Remove exercise", systemImage: "trash", role: .destructive) { session.remove(we) }
            #endif
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .padding(.leading, 4)
        }
    }

    private func clock(_ s: Int) -> String { "\(s / 60):\(String(format: "%02d", s % 60))" }
}

/// Column widths shared by the header and the rows.
enum SetColumns {
    static let set: CGFloat = 30
    static let prev: CGFloat = 76
    static let weight: CGFloat = 66
    static let reps: CGFloat = 46
    static let rpe: CGFloat = 40
    static let tick: CGFloat = 40
}

struct SetHeaderRow: View {
    var exercise: Exercise?

    var body: some View {
        HStack(spacing: 6) {
            Text("SET").frame(width: SetColumns.set)
            Text("PREVIOUS").frame(minWidth: SetColumns.prev, maxWidth: 150, alignment: .leading)
            // A pair of dumbbells or kettlebells: weight is per bell, and there are two.
            Text(Units.symbol.uppercased() + (exercise?.bells == 2 ? " ×2" : ""))
                .frame(minWidth: SetColumns.weight, maxWidth: 130)
            Text(exercise?.tracking == .distance ? Units.distanceSymbol.uppercased() : "REPS")
                .frame(minWidth: SetColumns.reps, maxWidth: 110)
            Text("RPE").frame(minWidth: SetColumns.rpe, maxWidth: 70)
            Image(systemName: "checkmark").frame(minWidth: SetColumns.tick, maxWidth: 70)
        }
        .font(.caption2.weight(.semibold))
        .foregroundStyle(.secondary)
    }
}

/// One line per set: number, previous, weight, reps, RPE, tick. No second line.
struct SetRow: View {
    @Environment(WorkoutSession.self) private var session
    @Bindable var set: SetEntry
    let we: WorkoutExercise
    @State private var weightError = 0

    var body: some View {
        HStack(spacing: 6) {
            kindMenu
            previousButton
            NumberField(value: set.weight, isInteger: false, onFocus: focused, clearsWhileEditing: session.requiresWeight(set), onFinish: { value in
                if value <= 0, session.requiresWeight(set) { session.rejectWeight(on: set) }
            }) { session.setWeight($0, on: set) }
                .keyframeAnimator(initialValue: CGFloat.zero, trigger: weightError) { field, progress in
                    field.overlay {
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(.red.opacity(progress > 0 ? min(1, (1 - progress) * 3) : 0), lineWidth: 2)
                            .allowsHitTesting(false)
                    }
                    .offset(x: sin(progress * .pi * 6) * 5 * (1 - progress))
                } keyframes: { _ in
                    MoveKeyframe(0)
                    LinearKeyframe(1, duration: 0.55)
                }
                .onChange(of: session.weightErrorCount) {
                    if session.rejectedWeightSet == set.persistentModelID { weightError += 1 }
                }
                .frame(minWidth: SetColumns.weight, maxWidth: 130)
            NumberField(value: set.amount, isInteger: !set.isDistance, onFocus: focused) { session.setAmount($0, on: set) }
                .frame(minWidth: SetColumns.reps, maxWidth: 110)
            rpeMenu
            tickButton
        }
        // A left/right pair sits tight together as one set.
        .padding(.top, set.side == .right ? 0 : 3)
        .padding(.bottom, set.side == .left ? 0 : set.side == .right ? 6 : 3)
        .background(set.isCompleted ? Color.liftGreen.opacity(0.18) : .clear, in: .rect(cornerRadius: 8))
        .animation(.snappy(duration: 0.25), value: set.isCompleted)
        // The bottom Tick button logs only a set that is on screen (F16).
        .onScrollVisibilityChange(threshold: 0.6) { session.setRow(set, isVisible: $0) }
        .onDisappear { session.setRow(set, isVisible: false) }
        .overlay(alignment: .topLeading) {
            if !(set.records ?? []).isEmpty {
                Image(systemName: "trophy.fill")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .offset(x: 2, y: -2)
            }
        }
    }

    private func focused() { session.editing(we) }

    private var kindMenu: some View {
        Menu {
            ForEach(SetKind.allCases) { k in
                Button(k.label) {
                    Feedback.select()
                    focused()
                    set.kind = k
                    we.partner(of: set)?.kind = k
                }
            }
            Divider()
            Button("Delete set", role: .destructive) { session.delete(set) }
        } label: {
            VStack(spacing: 0) {
                if set.side != .right {
                    Text(set.kind == .working ? "\(we.workingNumber(of: set) ?? 0)" : set.kind.short)
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(kindColor)
                }
                if let side = set.side {
                    Text(side.rawValue)
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: SetColumns.set, height: 34)
        }
    }

    private var kindColor: Color {
        switch set.kind {
        case .warmup: .orange
        case .working: .primary
        case .drop: .purple
        case .failure: .red
        }
    }

    /// The same set last session; tap to copy it in.
    private var previous: SetEntry? {
        guard let prev = we.previousSession else { return nil }
        let mine = we.orderedSets.filter { $0.kind == set.kind && $0.side == set.side }
        // Last time may have been logged without sides; fall back to those rows.
        let sided = prev.orderedSets.filter { $0.kind == set.kind && $0.side == set.side }
        let theirs = sided.isEmpty ? prev.orderedSets.filter { $0.kind == set.kind && $0.isSetMarker } : sided
        guard let i = mine.firstIndex(where: { $0 === set }), i < theirs.count else { return nil }
        return theirs[i]
    }

    private var previousButton: some View {
        Button {
            if let p = previous {
                Feedback.select()
                focused()
                set.weight = p.weight
                set.reps = p.reps
                set.distance = p.distance
                set.rpe = p.rpe
            }
        } label: {
            Group {
                if let p = previous {
                    Text(p.label + (p.rpe.map { " @\(RPE.format($0))" } ?? ""))
                } else {
                    Text("—")
                }
            }
            .font(.footnote.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minWidth: SetColumns.prev, maxWidth: 150, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private var rpeMenu: some View {
        Menu {
            Button("None") { Feedback.select(); focused(); set.rpe = nil }
            ForEach(RPE.values.reversed(), id: \.self) { v in
                Button(RPE.format(v)) { Feedback.select(); focused(); set.rpe = v }
            }
        } label: {
            Text(set.rpe.map(RPE.format) ?? "–")
                .font(.subheadline.monospacedDigit())
                .frame(minWidth: SetColumns.rpe, maxWidth: 70, minHeight: 34, maxHeight: 34)
                .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
        }
        .foregroundStyle(set.rpe == nil ? .secondary : .primary)
    }

    private var tickButton: some View {
        Button {
            if set.isCompleted { session.untick(set) } else { session.tick(set) }
        } label: {
            Image(systemName: "checkmark")
                .font(.headline.weight(.bold))
                .symbolEffect(.bounce, value: set.isCompleted)
                .frame(minWidth: SetColumns.tick, maxWidth: 70, minHeight: 34, maxHeight: 34)
                .background(set.isCompleted ? Color.liftGreen : Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
                .foregroundStyle(set.isCompleted ? .black : .secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(set.isCompleted ? "Untick set" : "Tick set")
    }
}

/// A number field that selects its contents on focus, so you type over the old value.
struct NumberField: View {
    let value: Double
    let isInteger: Bool
    var onFocus: () -> Void = {}
    var clearsWhileEditing = false
    var onFinish: ((Double) -> Void)? = nil
    let onCommit: (Double) -> Void

    @State private var text = ""
    @State private var selection: TextSelection?
    @FocusState private var focused: Bool

    var body: some View {
        TextField("0", text: $text, selection: $selection)
            .keyboardType(isInteger ? .numberPad : .decimalPad)
            .multilineTextAlignment(.center)
            .font(.body.weight(.semibold).monospacedDigit())
            .frame(height: 34)
            .background(Color(.tertiarySystemFill), in: .rect(cornerRadius: 8))
            .focused($focused)
            .onAppear { text = format(value) }
            .onChange(of: value) { _, v in if !focused { text = format(v) } }
            .onChange(of: text) { _, t in
                guard focused else { return }
                if t.isEmpty {
                    if clearsWhileEditing { onCommit(0) }
                    return
                }
                if let v = Double(t.replacingOccurrences(of: ",", with: ".")) { onCommit(v) }
            }
            .onChange(of: focused) { _, f in
                if f {
                    onFocus()
                    DispatchQueue.main.async {
                        selection = TextSelection(range: text.startIndex..<text.endIndex)
                    }
                } else {
                    if text.isEmpty { onCommit(0) }
                    if let entered = Double(text.replacingOccurrences(of: ",", with: ".")) {
                        onFinish?(entered)
                    } else if text.isEmpty {
                        onFinish?(0)
                    }
                    text = format(value)
                }
            }
            .toolbar {
                if focused {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") { focused = false }
                            .fontWeight(.semibold)
                    }
                }
            }
    }

    private func format(_ v: Double) -> String {
        if v == 0 { return "" }
        return isInteger ? String(Int(v)) : Units.format(v)
    }
}

// MARK: - Closed / tall layout: context strip and overlay

/// The right pane's single most important number, pinned above the log. Tap for the full view.
struct ContextStrip: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        Button {
            session.contextExpanded.toggle()
        } label: {
            HStack(spacing: 12) {
                content
                Spacer(minLength: 4)
                if let w = session.workout {
                    let p = WorkoutProgress(w)
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("\(p.done)/\(p.planned) sets").font(.caption.weight(.semibold).monospacedDigit())
                            .contentTransition(.numericText())
                        Text(timerInterval: w.startedAt...Date.distantFuture, countsDown: false)
                            .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .fixedSize()
                }
                Image(systemName: session.contextExpanded ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemBackground))
            .overlay(alignment: .bottom) { progressLine }
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottom) {
            if let b = session.prBanner {
                PRBannerView(banner: b).offset(y: 44).allowsHitTesting(false)
            }
        }
        .zIndex(1)
    }

    /// Whole-workout progress along the strip's bottom edge.
    @ViewBuilder private var progressLine: some View {
        if let w = session.workout {
            let f = WorkoutProgress(w).fraction
            GeometryReader { g in
                Rectangle().fill(Color.liftGreen).frame(width: g.size.width * f)
                    .animation(.snappy(duration: 0.22), value: f)
            }
            .frame(height: 3)
        }
    }

    @ViewBuilder private var content: some View {
        if let start = session.restStartedAt, let end = session.restEndsAt {
            HStack(spacing: 10) {
                Text(session.restTitle).font(.caption.weight(.heavy)).foregroundStyle(session.restTint)
                Text(timerInterval: start...end, countsDown: true)
                    .font(.title2.weight(.bold).monospacedDigit())
                if let we = session.current, let s = we.nextOpenSet {
                    Text("next \(s.label)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        } else {
            switch session.pane {
            case .preSet(let we):
                if let s = we.nextOpenSet {
                    HStack(spacing: 8) {
                        Text(s.label).font(.title2.weight(.bold).monospacedDigit())
                        Text(we.name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else {
                    Text(we.name).font(.headline)
                }
            case .resting(let we):
                Text(we.name).font(.headline)
            case .exerciseDone(_, let next):
                Text(next.map { "Next: \($0.name)" } ?? "All exercises done")
                    .font(.headline)
            case .summary:
                Text("Workout summary").font(.headline)
            case .idle:
                Text("Add an exercise to start").font(.headline).foregroundStyle(.secondary)
            }
        }
    }
}

struct ContextOverlay: View {
    @Environment(WorkoutSession.self) private var session

    var body: some View {
        VStack(spacing: 0) {
            if session.pane != .summary {
                VStack(spacing: 10) {
                    SessionDashboard(compact: true)
                    #if !APPCLIP
                    MusicCard(compact: true)
                    #endif
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
                Divider()
            }
            ContextPane(wide: false)
                .frame(maxHeight: .infinity)
            Button {
                session.contextExpanded = false
            } label: {
                Capsule().fill(.secondary).frame(width: 40, height: 5)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
        .background(Color(.secondarySystemBackground))
        .clipShape(.rect(bottomLeadingRadius: 20, bottomTrailingRadius: 20))
        .shadow(radius: 12)
        .padding(.top, 50)
        .gesture(DragGesture().onEnded { v in
            if v.translation.height < -40 { session.contextExpanded = false }
        })
    }
}
