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

    /// Under the amount in the ring: "1.2 / 2.4 L" (litres rounded down, like the widgets, G1).
    public var totalText: String {
        "\(FuelyFormat.compactLitres(totalML)) / \(FuelyFormat.compactLitres(goalML)) L"
    }

    /// VoiceOver value of the ring: "1.2 liters of 2.4 liters, 50 percent".
    public var accessibilityValue: String {
        "\(FuelyFormat.waterSpoken(totalML)) of \(FuelyFormat.waterSpoken(goalML)), "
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
    public static let logTitle = "Log"
    public static let undoTitle = "Undo"
    public static let ringLabel = "Water today"
    public static let amountLabel = "Amount"
    public static let amountHint = "Turn the Digital Crown to change the amount."

    /// The big button's VoiceOver label.
    public static func buttonLabel(_ button: WatchLogButton, amountML: Int) -> String {
        switch button {
        case .log: "Log \(FuelyFormat.waterSpoken(amountML)) of water"
        case .undo: "Undo \(FuelyFormat.waterSpoken(amountML)) of water"
        }
    }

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
