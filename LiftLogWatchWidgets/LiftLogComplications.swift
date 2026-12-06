import SwiftUI
import WidgetKit

@main
struct LiftLogWatchWidgets: WidgetBundle {
    var body: some Widget {
        LiftLogComplication()
    }
}

/// A watch face complication: the next routine when idle, the current set and rest countdown
/// during a workout. Tapping it opens LiftLog.
struct LiftLogComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LiftLogComplication", provider: Provider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("LiftLog")
        .description("Your next routine, or the current set and rest timer.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryInline, .accessoryRectangular])
    }
}

struct Entry: TimelineEntry {
    var date: Date
    var state: WatchState
    /// Rest is showing at this entry's date.
    var resting: Bool { (state.restEndsAt ?? .distantPast) > date }
    var relevance: TimelineEntryRelevance? {
        // Puts LiftLog at the top of the Smart Stack while a workout is running.
        TimelineEntryRelevance(score: state.active ? (resting ? 100 : 80) : 0)
    }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry {
        var st = WatchState()
        st.upNext = "Upper A"
        return Entry(date: .now, state: st)
    }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : Entry(date: .now, state: ComplicationStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let state = ComplicationStore.load()
        var entries = [Entry(date: .now, state: state)]
        // When rest runs out, go back to showing the set.
        if let end = state.restEndsAt, end > .now { entries.append(Entry(date: end, state: state)) }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry
    private var st: WatchState { entry.state }

    private var setLine: String {
        guard st.hasSet else { return st.totalSets > 0 ? "All sets done" : st.workoutName }
        return "\(st.weightText) \(st.unit) × \(st.reps)\(st.repsUnit.map { " \($0)" } ?? "")"
    }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryCorner: corner
        case .accessoryInline: inline
        default: rectangular
        }
    }

    // MARK: Circular

    @ViewBuilder private var circular: some View {
        if st.active, entry.resting, let start = st.restStartedAt, let end = st.restEndsAt {
            ProgressView(timerInterval: start...end, countsDown: true) {
                Image(systemName: "timer")
            } currentValueLabel: {
                Text(timerInterval: start...end, countsDown: true)
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
            }
            .progressViewStyle(.circular)
            .widgetAccentable()
        } else if st.active {
            Gauge(value: Double(st.doneSets), in: 0...Double(max(st.totalSets, 1))) {
                Image(systemName: "dumbbell.fill")
            } currentValueLabel: {
                Text("\(st.doneSets)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .widgetAccentable()
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "dumbbell.fill")
                    .font(.title3)
                    .widgetAccentable()
            }
        }
    }

    // MARK: Corner

    @ViewBuilder private var corner: some View {
        if st.active, entry.resting, let start = st.restStartedAt, let end = st.restEndsAt {
            Image(systemName: "timer")
                .font(.title3)
                .widgetLabel {
                    ProgressView(timerInterval: start...end, countsDown: true) {
                        Text("Rest")
                    } currentValueLabel: {
                        Text(timerInterval: start...end, countsDown: true)
                    }
                }
                .widgetAccentable()
        } else if st.active {
            Text("\(st.doneSets)/\(st.totalSets)")
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .widgetLabel {
                    Gauge(value: Double(st.doneSets), in: 0...Double(max(st.totalSets, 1))) { Text("Sets") }
                }
                .widgetAccentable()
        } else {
            Image(systemName: "dumbbell.fill")
                .font(.title3)
                .widgetLabel(st.upNext ?? "LiftLog")
                .widgetAccentable()
        }
    }

    // MARK: Inline

    @ViewBuilder private var inline: some View {
        if st.active, entry.resting, let start = st.restStartedAt, let end = st.restEndsAt {
            Text("\(Image(systemName: "timer")) Rest \(Text(timerInterval: start...end, countsDown: true))")
        } else if st.active {
            Text("\(Image(systemName: "dumbbell.fill")) \(st.hasSet ? "\(st.exercise) \(setLine)" : setLine)")
        } else {
            Text("\(Image(systemName: "dumbbell.fill")) \(st.upNext.map { "Next: \($0)" } ?? "LiftLog")")
        }
    }

    // MARK: Rectangular

    @ViewBuilder private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if st.active {
                HStack(spacing: 4) {
                    Image(systemName: "dumbbell.fill").widgetAccentable()
                    Text(st.hasSet ? st.exercise : st.workoutName).font(.headline).lineLimit(1)
                }
                if entry.resting, let end = st.restEndsAt {
                    HStack(spacing: 4) {
                        Text(st.restLabel ?? "Rest").foregroundStyle(.secondary)
                        Text(timerInterval: entry.date...end, countsDown: true)
                            .monospacedDigit()
                            .widgetAccentable()
                    }
                } else {
                    Text(setLine).lineLimit(1)
                }
                Text(st.hasSet ? "\(st.setTitle) · \(st.doneSets)/\(st.totalSets) done" : "\(st.doneSets)/\(st.totalSets) sets done")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "dumbbell.fill").widgetAccentable()
                    Text("LiftLog").font(.headline)
                }
                Text(st.upNext.map { "Next: \($0)" } ?? "Start a workout").lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
