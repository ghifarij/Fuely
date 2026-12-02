import Foundation

/// Today's water on the watch (DECISIONS AW2, AW6): every `dietaryWater` sample in the watch's
/// HealthKit since local midnight, from all sources (W4). Resets at local midnight.
public enum WatchToday {
    /// Local midnight to the next local midnight around `now`.
    public static func interval(containing now: Date, calendar: Calendar) -> DateInterval {
        calendar.dateInterval(of: .day, for: now)
            ?? DateInterval(start: calendar.startOfDay(for: now), duration: 24 * 60 * 60)
    }

    /// The sum of every entry (negative amounts count as 0).
    public static func totalML(of entries: [WaterEntry]) -> Int {
        entries.reduce(0) { $0 + max($1.amountML, 0) }
    }

    /// When today's total has to be read again because a new day starts.
    public static func nextMidnight(after now: Date, calendar: Calendar) -> Date {
        interval(containing: now, calendar: calendar).end
    }
}

/// The ring on the watch: today's total against the goal; can pass 100% (W3).
public struct WatchProgress: Sendable, Hashable {
    public var totalML: Int
    public var goalML: Int

    public init(totalML: Int, goalML: Int) {
        self.totalML = max(totalML, 0)
        self.goalML = max(goalML, 0)
    }

    /// 0…∞ (1 = goal reached); 0 without a goal.
    public var fraction: Double {
        goalML > 0 ? Double(totalML) / Double(goalML) : 0
    }

    /// Large in the ring's centre: "1.2 L" (litres rounded down, like the widgets, G1).
    public var totalText: String {
        "\(FuelyFormat.compactLitres(totalML)) L"
    }

    /// Under the total in the ring: "of 2.4 L".
    public var goalText: String {
        "of \(FuelyFormat.compactLitres(goalML)) L"
    }

    /// VoiceOver value of the ring, read like its centre: "1.2 of 2.4 liters today, 50 percent".
    public var accessibilityValue: String {
        "\(FuelyFormat.compactLitres(totalML)) of \(FuelyFormat.compactLitres(goalML)) liters today, "
            + "\(FuelyFormat.percentValue(fraction)) percent"
    }
}

/// Whether the watch can log (DECISIONS AW7). HealthKit is required: without write access to
/// water there is no logging and no local queue.
public enum WatchHealthAccess: Sendable, Hashable {
    /// Fuely may write water.
    case ready
    /// Not asked yet; the watch asks when it opens.
    case needsPermission
    /// Write access to water is off.
    case denied
    /// HealthKit isn't available on this device.
    case unavailable

    public init(_ status: HealthAccessStatus) {
        switch status {
        case .allowed: self = .ready
        case .notDetermined: self = .needsPermission
        case .denied: self = .denied
        case .unavailable: self = .unavailable
        }
    }

    public var canLog: Bool { self == .ready }
}

/// The watch app's text (English only).
public enum WatchCopy {
    public static let mainTitle = "Water"
    public static let ringLabel = "Water today"
    public static let undoTitle = "Undo"

    /// The bottom toolbar after a log (with a ✓ symbol before it): "400 ml · Undo".
    public static func undoBarTitle(_ ml: Int) -> String { "\(ml) ml · \(undoTitle)" }

    /// VoiceOver label of that toolbar item: "Logged 400 milliliters. Undo".
    public static func undoLabel(_ ml: Int) -> String { "\(loggedAnnouncement(ml)). \(undoTitle)" }

    /// Announced by VoiceOver after a log: "Logged 400 milliliters".
    public static func loggedAnnouncement(_ ml: Int) -> String { "Logged \(FuelyFormat.waterSpoken(ml))" }

    // MARK: Presets and the Custom editor (AW2, AW3)

    /// A preset's unit, under its number ("250" / "ml").
    public static let unit = "ml"
    /// VoiceOver label of a preset: "Log 250 milliliters".
    public static func presetLabel(_ ml: Int) -> String { "Log \(FuelyFormat.waterSpoken(ml))" }

    /// The button under the ring that opens the crown editor.
    public static let customTitle = "Custom"
    public static let customLabel = "Custom amount"

    /// The editor's title, its amount's VoiceOver label and hint, and its Log button.
    public static let editorTitle = "Custom"
    public static let amountLabel = "Amount"
    public static let editorHint = "Turn the Digital Crown to change the amount."
    public static let logTitle = "Log"
    /// VoiceOver label of the editor's Log button: "Log 400 milliliters".
    public static func editorLogLabel(_ ml: Int) -> String { presetLabel(ml) }

    /// What the screen says instead of logging (AW7); nil when logging works.
    public static func accessMessage(_ access: WatchHealthAccess) -> (title: String, body: String)? {
        switch access {
        case .ready, .needsPermission:
            nil
        case .denied:
            ("Health access needed",
             "Fuely logs water to Apple Health. To turn it on, open Settings on your iPhone, then "
                + "Health → Data Access & Devices → Fuely, or the Health settings in the Watch app, "
                + "and allow Water.")
        case .unavailable:
            ("Health unavailable",
             "Apple Health isn't available on this watch, so Fuely can't log water here. "
                + "Log on your iPhone instead.")
        }
    }

    public static let saveFailed = "Couldn't save to Health. Try again."
    public static let undoFailed = "Couldn't undo. Delete it on your iPhone."
}
