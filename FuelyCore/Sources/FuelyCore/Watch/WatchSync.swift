import Foundation

/// When the iPhone pushes its `WatchContext` and how the watch reads it (DECISIONS AW6).
public enum WatchContextSync {
    /// The iPhone has to call `updateApplicationContext` when nothing valid was sent yet or the
    /// goal / default amount differ from `lastSent` (the session's `applicationContext`).
    public static func needsPush(_ context: WatchContext, lastSent: [String: Any]) -> Bool {
        guard lastSent[WatchPayloadKey.version] as? Int == WatchContext.schemaVersion,
              lastSent[WatchPayloadKey.type] as? String == WatchContext.type,
              lastSent[WatchPayloadKey.goalML] as? Int == context.goalML,
              lastSent[WatchPayloadKey.defaultAmountML] as? Int == context.defaultAmountML else { return true }
        return false
    }

    /// The context the watch received (`receivedApplicationContext` or a new one). nil when nothing
    /// was received yet, so the cached context stays; anything else reads as
    /// `WatchContext(dictionary:)` (an unknown version falls back to 2400 / 250 ml).
    public static func received(_ dictionary: [String: Any]) -> WatchContext? {
        dictionary.isEmpty ? nil : WatchContext(dictionary: dictionary)
    }
}
