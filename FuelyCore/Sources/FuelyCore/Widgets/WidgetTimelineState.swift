import Foundation

/// What every widget timeline is built from: the App Group store, read once per timeline (never
/// HealthKit, DECISIONS W4). The widget's `FuelyTimelineLoader` wraps these moments in WidgetKit
/// entries; keeping the composition here lets the performance tests measure the same code.
public struct WidgetTimelineState: Sendable {
    public let settings: FuelySettings
    public let waterLog: WaterLog
    public let snapshot: HealthSnapshot?
    /// The draft of the side (Home Screen / lock screen) this timeline's widget is on (see `load(from:slot:)`).
    public let draft: WaterDraft?

    public static let empty = WidgetTimelineState(settings: .default, waterLog: WaterLog(), snapshot: nil, draft: nil)

    public init(settings: FuelySettings, waterLog: WaterLog, snapshot: HealthSnapshot?, draft: WaterDraft?) {
        self.settings = settings
        self.waterLog = waterLog
        self.snapshot = snapshot
        self.draft = draft
    }

    /// Reads settings, the water log, the Health snapshot and the picker draft of the widget's
    /// `slot` only (nil: a widget without a picker, e.g. Fuely Text, skips the draft file).
    public static func load(from store: FuelyStore, slot: WaterDraft.Slot?) throws -> WidgetTimelineState {
        try FuelySignpost.interval("Widget store load") {
            // An unreadable draft just means Idle; it must never hide the water total.
            let draft = slot.flatMap { try? store.waterDraft(in: $0) }
            return WidgetTimelineState(settings: try store.settings(), waterLog: try store.waterLog(),
                                       snapshot: try store.healthSnapshot(), draft: draft)
        }
    }

    public func summary(at date: Date, calendar: Calendar) -> TodaySummary {
        TodaySummary.make(settings: settings, waterLog: waterLog, snapshot: snapshot, now: date, calendar: calendar)
    }

    /// One widget moment: the summary for `date` and the picker draft still open then (nil = Idle).
    public struct Moment: Sendable {
        public let date: Date
        public let summary: TodaySummary
        public let draft: WaterDraft?
    }

    /// The moments of one timeline from `now` (see `WidgetTimelinePlan.entryDates(…draftExpiry:)`).
    /// Idle: every 15 min through the drinking window for about the next hour, then one more plan
    /// date (window end / midnight outside it), where the widget reloads (`.atEnd`). An open picker
    /// (W6b): just now and its expiry, which draws Idle again; the Idle timeline loads after that.
    public func timelineMoments(now: Date, calendar: Calendar) -> [Moment] {
        let draft = WaterDraft.active(draft, at: now)
        let dates = WidgetTimelinePlan.entryDates(from: now, window: settings.drinkingWindow, calendar: calendar,
                                                  draftExpiry: draft?.expiresAt)
        return dates.map {
            Moment(date: $0, summary: summary(at: $0, calendar: calendar), draft: WaterDraft.active(draft, at: $0))
        }
    }
}
