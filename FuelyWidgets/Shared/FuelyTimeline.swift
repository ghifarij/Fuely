import FuelyCore
import Foundation
import WidgetKit

/// One moment of every Fuely widget: the Today summary recomputed for `date` from the App Group
/// store (never HealthKit, DECISIONS W4), plus the settings the (+) button needs (W6a).
struct FuelyEntry: TimelineEntry {
    let date: Date
    let summary: TodaySummary
    let settings: FuelySettings
    /// What Fuely Circle shows (G4); the other widgets ignore it.
    var metric: WidgetMetric = .water
    /// The open amount picker (W6b) of this widget's side (Home Screen / lock screen), only while
    /// it is active at `date`; nil = Idle.
    var draft: WaterDraft? = nil
}

/// Builds timelines from the App Group store. Each entry recomputes pace and day rollover for its
/// own date (see `WidgetTimelinePlan`), so the widget stays current without HealthKit. The
/// composition lives in FuelyCore (`WidgetTimelineState`) so the performance tests measure it.
enum FuelyTimelineLoader {
    /// Retry soon when the store can't be read (e.g. first unlock not yet happened).
    static let retryInterval: TimeInterval = 15 * 60

    static func timeline(slot: WaterDraft.Slot?, now: Date = .now, calendar: Calendar = .current,
                         metric: WidgetMetric = .water) -> Timeline<FuelyEntry> {
        guard let state = loadState(slot: slot) else {
            let entry = FuelyEntry(date: now, summary: WidgetTimelineState.empty.summary(at: now, calendar: calendar),
                                   settings: .default, metric: metric)
            return Timeline(entries: [entry], policy: .after(now.addingTimeInterval(retryInterval)))
        }
        let entries = state.timelineMoments(now: now, calendar: calendar).map {
            FuelyEntry(date: $0.date, summary: $0.summary, settings: state.settings, metric: metric, draft: $0.draft)
        }
        // Reload after the last entry (about an hour ahead, or the window start / midnight outside the
        // drinking window); the app and the widget intents also reload on writes.
        return Timeline(entries: entries, policy: .atEnd)
    }

    /// The current entry (widget gallery / transient snapshot).
    static func entry(slot: WaterDraft.Slot?, now: Date = .now, calendar: Calendar = .current,
                      metric: WidgetMetric = .water) -> FuelyEntry {
        let state = loadState(slot: slot) ?? .empty
        return FuelyEntry(date: now, summary: state.summary(at: now, calendar: calendar), settings: state.settings, metric: metric,
                          draft: WaterDraft.active(state.draft, at: now))
    }

    private static func loadState(slot: WaterDraft.Slot?) -> WidgetTimelineState? {
        do {
            return try WidgetTimelineState.load(from: try FuelyStore.appGroup(), slot: slot)
        } catch {
            return nil
        }
    }
}

/// Timelines for the widgets without configuration (Text, Line, Rings, Home Screen). `kind` picks
/// which picker draft the widget shows (`WaterDraft.Slot`: Home Screen or lock screen; none for Text).
struct FuelyProvider: TimelineProvider {
    let slot: WaterDraft.Slot?

    init(kind: String) {
        slot = WaterDraft.Slot(kind: kind)
    }

    func placeholder(in context: Context) -> FuelyEntry {
        WidgetSamples.entry(.onTrack)
    }

    func getSnapshot(in context: Context, completion: @escaping (FuelyEntry) -> Void) {
        if context.isPreview { return completion(WidgetSamples.entry(.onTrack)) }
        let entry = FuelySignpost.interval("Widget entry", "\(context.family)") { FuelyTimelineLoader.entry(slot: slot) }
        completion(entry)
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<FuelyEntry>) -> Void) {
        let timeline = FuelySignpost.interval("Widget timeline", "\(context.family)") { FuelyTimelineLoader.timeline(slot: slot) }
        completion(timeline)
    }
}

/// Timelines for Fuely Circle, whose metric is picked by the user (G4).
struct FuelyCircleProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> FuelyEntry {
        WidgetSamples.entry(.onTrack)
    }

    func snapshot(for configuration: FuelyCircleConfiguration, in context: Context) async -> FuelyEntry {
        if context.isPreview { return WidgetSamples.entry(.onTrack, metric: configuration.metric.metric) }
        let metric = configuration.metric.metric
        return FuelySignpost.interval("Widget entry", "\(context.family) \(metric.rawValue)") {
            FuelyTimelineLoader.entry(slot: .lockScreen, metric: metric)
        }
    }

    func timeline(for configuration: FuelyCircleConfiguration, in context: Context) async -> Timeline<FuelyEntry> {
        let metric = configuration.metric.metric
        return FuelySignpost.interval("Widget timeline", "\(context.family) \(metric.rawValue)") {
            FuelyTimelineLoader.timeline(slot: .lockScreen, metric: metric)
        }
    }
}
