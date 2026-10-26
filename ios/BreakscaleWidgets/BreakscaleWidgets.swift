import SwiftUI
import WidgetKit
import ActivityKit
import AppIntents

struct SummaryEntry: TimelineEntry { let date: Date; let snapshot: BreakscaleSnapshot? }
struct SummaryProvider: TimelineProvider {
    func placeholder(in context: Context) -> SummaryEntry { SummaryEntry(date: .now, snapshot: nil) }
    func getSnapshot(in context: Context, completion: @escaping (SummaryEntry) -> Void) { completion(SummaryEntry(date: .now, snapshot: BreakscaleSharedStore.snapshot())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SummaryEntry>) -> Void) {
        let now = Date(), value = BreakscaleSharedStore.snapshot()
        let expiry = value.map { Date(timeIntervalSince1970: $0.expiresAt) } ?? now
        var entries = [SummaryEntry(date: now, snapshot: value)]
        if expiry > now { entries.append(SummaryEntry(date: expiry, snapshot: value)) }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(900))))
    }
}
struct SummaryView: View {
    let entry: SummaryEntry
    let section: String
    let title: String
    var body: some View {
        let fresh = entry.snapshot.map { entry.date.timeIntervalSince1970 < $0.expiresAt && entry.date.timeIntervalSince1970 >= $0.generatedAt - 60 } ?? false
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
            if fresh, let metrics = entry.snapshot?.sections[section], !metrics.isEmpty {
                ForEach(Array(metrics.prefix(5).enumerated()), id: \.offset) { _, metric in
                    HStack { Text(metric.label).font(.caption2).lineLimit(1); Spacer(minLength: 4); Text(metric.value).font(.caption.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65) }
                }
                Spacer(minLength: 0)
                if let snapshot = entry.snapshot { Text(Date(timeIntervalSince1970: snapshot.generatedAt), style: .time).font(.caption2).foregroundStyle(.secondary) }
            } else {
                Text(entry.snapshot?.refreshLabel ?? NSLocalizedString("widget-refresh", comment: "")).font(.caption)
                Spacer(minLength: 0)
            }
        }.accessibilityElement(children: .combine)
         .accessibilityLabel(fresh ? ([title] + (entry.snapshot?.sections[section] ?? []).map { "\($0.label), \($0.value)" }).joined(separator: ". ") : entry.snapshot?.refreshLabel ?? NSLocalizedString("widget-refresh", comment: ""))
         .accessibilityIdentifier("native-widget-\(section)")
         .widgetURL(URL(string: "breakscale://native/\(section)"))
         .containerBackground(.fill.tertiary, for: .widget)
    }
}
struct BreakscaleSummaryWidget: Widget {
    let kind: String
    let section: String
    let title: String
    init() { self.init(kind: "BreakscaleCalories", section: "daily", title: NSLocalizedString("widget-calories", comment: "")) }
    init(kind: String, section: String, title: String) { self.kind = kind; self.section = section; self.title = title }
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SummaryProvider()) { SummaryView(entry: $0, section: section, title: title) }
            .configurationDisplayName(title).description(NSLocalizedString("widget-description", comment: ""))
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}


struct WorkoutActivityView: View {
    let context: ActivityViewContext<BreakscaleWorkoutAttributes>
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(context.attributes.title).font(.caption).lineLimit(1)
                Spacer(minLength: 4)
                Text(context.state.progress).font(.caption2).lineLimit(1)
            }
            Text(context.state.exercise).font(.headline).lineLimit(1).minimumScaleFactor(0.65)
            if context.isStale { Text(context.state.refreshLabel).font(.caption).lineLimit(2) }
            else if let deadline = context.state.restEnd {
                HStack(spacing: 12) {
                    Text(timerInterval: Date.distantPast...deadline, countsDown: true)
                        .font(.title2.monospacedDigit()).frame(maxWidth: 130).lineLimit(1).minimumScaleFactor(0.6)
                        .accessibilityLabel(context.state.restLabel)
                    Spacer(minLength: 0)
                    Button(intent: AdjustRestIntent(session: context.attributes.session, skip: false)) { Text("+30 s").lineLimit(1) }
                        .accessibilityIdentifier("live-rest-plus")
                    Button(intent: AdjustRestIntent(session: context.attributes.session, skip: true)) { Image(systemName: "forward.end.fill") }
                        .accessibilityLabel(context.state.skipLabel).accessibilityIdentifier("live-rest-skip")
                }.buttonStyle(.bordered).controlSize(.small)
            }
        }.foregroundStyle(.white).padding(12)
         .activityBackgroundTint(.black.opacity(0.85)).activitySystemActionForegroundColor(.white)
    }
}
struct BreakscaleWorkoutActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: BreakscaleWorkoutAttributes.self) { context in
            WorkoutActivityView(context: context).widgetURL(URL(string: "breakscale://native/workout"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { Text(context.attributes.title).font(.caption).lineLimit(1) }
                DynamicIslandExpandedRegion(.trailing) { Text(context.state.progress).font(.caption).lineLimit(1) }
                DynamicIslandExpandedRegion(.bottom) { WorkoutActivityView(context: context) }
            } compactLeading: { Image(systemName: "figure.strengthtraining.traditional") }
            compactTrailing: {
                if let end = context.state.restEnd { Text(timerInterval: Date.distantPast...end, countsDown: true).frame(width: 48).monospacedDigit() }
                else { Image(systemName: "dumbbell.fill") }
            } minimal: { Image(systemName: "dumbbell.fill") }
            .widgetURL(URL(string: "breakscale://native/workout"))
        }
    }
}
@main
struct BreakscaleWidgets: WidgetBundle {
    var body: some Widget {
        BreakscaleSummaryWidget(kind: "BreakscaleCalories", section: "daily", title: NSLocalizedString("widget-calories", comment: ""))
        BreakscaleSummaryWidget(kind: "BreakscaleHydration", section: "hydration", title: NSLocalizedString("widget-hydration", comment: ""))
        BreakscaleSummaryWidget(kind: "BreakscaleSteps", section: "steps", title: NSLocalizedString("widget-steps", comment: ""))
        BreakscaleSummaryWidget(kind: "BreakscaleRecovery", section: "recovery", title: NSLocalizedString("widget-recovery", comment: ""))
        BreakscaleSummaryWidget(kind: "BreakscaleWorkouts", section: "workouts", title: NSLocalizedString("widget-workouts", comment: ""))
        BreakscaleWorkoutActivity()
    }
}
