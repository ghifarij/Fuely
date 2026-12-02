import Foundation

/// Keys of the `[String: Any]` dictionaries Fuely sends over WatchConnectivity. Every payload
/// carries `version` and `type`. Additive changes keep version 1; a breaking change bumps it, and a
/// reader refuses a version it doesn't know (the message is dropped, the context falls back).
public enum WatchPayloadKey {
    public static let version = "fuely.v"
    public static let type = "fuely.type"
    // Water message (watch → iPhone).
    public static let kind = "kind"
    public static let syncID = "syncID"
    public static let amountML = "amountML"
    /// Seconds since 1970 (a `Double`, so the dictionary stays a plain property list).
    public static let date = "date"
    // Context (iPhone → watch).
    public static let goalML = "goalML"
    public static let defaultAmountML = "defaultAmountML"
}

/// The nudge the watch sends to the iPhone after logging or undoing a drink (DECISIONS AW4).
/// HealthKit stays the source of truth; this only lets the iPhone update its store, widgets and
/// reminders right away. `entryID` is the HealthKit sync identifier of the watch's sample.
public struct WatchWaterMessage: Codable, Sendable, Hashable {
    public static let type = "fuely.water"
    public static let schemaVersion = 1
    /// Amounts a message may carry: the Crown range (AW3).
    public static let amountRangeML = CrownAmount.rangeML

    public enum Kind: String, Codable, Sendable, Hashable {
        /// A drink was logged on the watch (its HealthKit sample is written).
        case log
        /// The watch's Undo deleted that drink's HealthKit sample.
        case undo
    }

    public var kind: Kind
    /// The entry id = `HKMetadataKeySyncIdentifier` of the watch's sample.
    public var entryID: UUID
    public var amountML: Int
    /// When the drink was logged (the sample's start date).
    public var date: Date

    public init(kind: Kind, entryID: UUID, amountML: Int, date: Date) {
        self.kind = kind
        self.entryID = entryID
        self.amountML = amountML
        self.date = date
    }

    /// The sync identifier as written to HealthKit.
    public var syncID: String { entryID.uuidString }

    private enum CodingKeys: String, CodingKey {
        case kind, entryID = "syncID", amountML, date
    }

    public var dictionary: [String: Any] {
        [
            WatchPayloadKey.version: Self.schemaVersion,
            WatchPayloadKey.type: Self.type,
            WatchPayloadKey.kind: kind.rawValue,
            WatchPayloadKey.syncID: syncID,
            WatchPayloadKey.amountML: amountML,
            WatchPayloadKey.date: date.timeIntervalSince1970,
        ]
    }

    /// Reads a received dictionary; nil when it isn't a valid version-1 water message.
    public init?(dictionary: [String: Any]) {
        guard dictionary[WatchPayloadKey.version] as? Int == Self.schemaVersion,
              dictionary[WatchPayloadKey.type] as? String == Self.type,
              let kind = (dictionary[WatchPayloadKey.kind] as? String).flatMap(Kind.init(rawValue:)),
              let id = (dictionary[WatchPayloadKey.syncID] as? String).flatMap(UUID.init(uuidString:)),
              let amount = dictionary[WatchPayloadKey.amountML] as? Int, Self.amountRangeML.contains(amount),
              let seconds = dictionary[WatchPayloadKey.date] as? Double, seconds.isFinite
        else { return nil }
        self.init(kind: kind, entryID: id, amountML: amount, date: Date(timeIntervalSince1970: seconds))
    }
}

/// What the iPhone pushes to the watch with `updateApplicationContext` (DECISIONS AW6); the watch
/// caches it. Missing or invalid values fall back to 2400 ml (W2b) / 250 ml (W6).
public struct WatchContext: Codable, Sendable, Hashable {
    public static let type = "fuely.context"
    public static let schemaVersion = 1
    public static let fallback = WatchContext(goalML: FuelySettings.default.waterGoalML,
                                              defaultAmountML: WaterLogging.defaultWidgetAmountML)

    /// Today's water goal in ml.
    public var goalML: Int
    /// The Crown's starting amount: the iPhone's default widget amount (AW3).
    public var defaultAmountML: Int

    public init(goalML: Int, defaultAmountML: Int) {
        self.goalML = goalML
        self.defaultAmountML = defaultAmountML
    }

    public init(settings: FuelySettings) {
        self.init(goalML: settings.waterGoalML, defaultAmountML: settings.widgetAmountML)
    }

    public var dictionary: [String: Any] {
        [
            WatchPayloadKey.version: Self.schemaVersion,
            WatchPayloadKey.type: Self.type,
            WatchPayloadKey.goalML: goalML,
            WatchPayloadKey.defaultAmountML: defaultAmountML,
        ]
    }

    /// Reads a received context. Never fails: an unknown version or another payload gives
    /// `fallback`; a missing or out-of-range field takes its fallback value.
    public init(dictionary: [String: Any]) {
        guard dictionary[WatchPayloadKey.version] as? Int == Self.schemaVersion,
              dictionary[WatchPayloadKey.type] as? String == Self.type else {
            self = .fallback
            return
        }
        self.init(validatingGoalML: dictionary[WatchPayloadKey.goalML] as? Int,
                  defaultAmountML: dictionary[WatchPayloadKey.defaultAmountML] as? Int)
    }

    /// Valid values kept, the rest from `fallback`.
    init(validatingGoalML goalML: Int?, defaultAmountML: Int?) {
        self.goalML = goalML.flatMap { SettingsLimits.waterGoalML.contains($0) ? $0 : nil }
            ?? Self.fallback.goalML
        self.defaultAmountML = defaultAmountML.flatMap { SettingsLimits.widgetAmountML.contains($0) ? $0 : nil }
            ?? Self.fallback.defaultAmountML
    }

    private enum CodingKeys: String, CodingKey {
        case goalML, defaultAmountML
    }

    /// Tolerant (the watch's cache): missing or invalid fields take their fallback values.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(validatingGoalML: try? c.decodeIfPresent(Int.self, forKey: .goalML),
                  defaultAmountML: try? c.decodeIfPresent(Int.self, forKey: .defaultAmountML))
    }
}
