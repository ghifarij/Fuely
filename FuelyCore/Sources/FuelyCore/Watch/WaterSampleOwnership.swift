import Foundation

/// Which HealthKit water samples are Fuely's own (DECISIONS W7, AW5): samples written by the
/// iPhone app or by Fuely's watch app. Fuely's own entries are deletable and undoable; other apps'
/// water is counted but read-only. On either device a sample's id is its
/// `HKMetadataKeySyncIdentifier` (the entry UUID, shared by the HealthKit copy and the watch nudge,
/// AW4), so the same drink is never counted twice.
public enum WaterSampleOwnership {
    public static let phoneAppBundleID = "com.afgaghifari.fuely"
    public static let watchAppSuffix = ".watchkitapp"
    public static var watchAppBundleID: String { phoneAppBundleID + watchAppSuffix }
    /// `HKMetadataKeySyncVersion` written with every Fuely sample, on the iPhone and the watch.
    public static let healthKitSyncVersion = 1

    /// The bundle ids that count as Fuely for an app whose own bundle id is `ownBundleID` (the
    /// iPhone app or its watch app): the iPhone app's id and its `.watchkitapp` companion.
    public static func fuelyBundleIDs(ownBundleID: String) -> Set<String> {
        let phone = ownBundleID.hasSuffix(watchAppSuffix) ? String(ownBundleID.dropLast(watchAppSuffix.count)) : ownBundleID
        return [phone, phone + watchAppSuffix]
    }

    /// Whether a sample from `sourceBundleID` is Fuely's own, seen from the app `ownBundleID`.
    public static func isFuelyOwned(sourceBundleID: String, ownBundleID: String) -> Bool {
        fuelyBundleIDs(ownBundleID: ownBundleID).contains(sourceBundleID)
    }
}
