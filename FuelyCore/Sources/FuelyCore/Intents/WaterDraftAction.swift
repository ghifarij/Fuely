import Foundation

/// The work behind the widget amount picker's App Intents (DECISIONS W6b). Each button changes
/// only its own side's draft (`WaterDraft.Slot`: Home Screen or lock screen) in the App Group
/// store and reloads only that side's widget kinds; ✓ then logs through `LogWaterAction` (store first, HealthKit later), which
/// reloads every widget.
///
/// The `AppIntent` types live in the app and widget targets (`FuelyWidgets/Shared`), not here,
/// for the same reason as `LogWaterIntent` (iOS 26's linkd rejects package-defined intents).
public enum WaterDraftAction {
    /// Applies a picker change to `slot`'s draft and returns it (nil = Idle).
    @discardableResult
    public static func apply(_ change: WaterDraft.Change, in slot: WaterDraft.Slot, store: FuelyStore,
                             now: Date = Date(), reload: Bool = true) throws -> WaterDraft? {
        try FuelySignpost.interval("Draft apply", change.signpostName) {
            // Settings are read only to start a draft: keep the common taps to one small file.
            let settings = change == .start ? try store.settings() : .default
            let draft = try store.updateWaterDraft(in: slot) { draft -> WaterDraft? in
                draft = WaterDraft.apply(change, to: draft, settings: settings, now: now)
                return draft
            }
            if reload { WidgetReload.kinds(slot.kinds).perform() }
            return draft
        }
    }

    /// Applies a picker change to `slot`'s draft in the App Group store.
    @discardableResult
    public static func apply(_ change: WaterDraft.Change, in slot: WaterDraft.Slot, now: Date = Date()) throws -> WaterDraft? {
        try apply(change, in: slot, store: try FuelyStore.appGroup(), now: now)
    }

    /// ✓: clears `slot`'s draft and returns the amount to log, or nil when it was stale or missing
    /// (a double tap or a late tap logs nothing). The other side's draft stays open.
    public static func takeCommit(in slot: WaterDraft.Slot, store: FuelyStore, now: Date) throws -> Int? {
        try store.updateWaterDraft(in: slot) { draft -> Int? in
            let amount = WaterDraft.amountToCommit(draft, now: now)
            draft = nil
            return amount
        }
    }

    /// ✓ on the App Group store: logs `slot`'s draft amount via `LogWaterAction` and returns that
    /// side's widgets to Idle. Returns the amount logged, or nil when nothing was logged.
    @discardableResult
    public static func commit(in slot: WaterDraft.Slot, now: Date = Date()) async throws -> Int? {
        let signpost = FuelySignpost.begin("Draft commit")
        defer { FuelySignpost.end(signpost) }
        let store = try FuelyStore.appGroup()
        guard let amount = try takeCommit(in: slot, store: store, now: now) else {
            // Nothing logged (stale or double tap): only this side's picker closes.
            WidgetReload.kinds(slot.kinds).perform()
            return nil
        }
        // Reloads the widgets itself.
        try await LogWaterAction.perform(amountML: amount, now: now)
        return amount
    }
}

extension WaterDraft.Change {
    /// The case name for signposts (no amounts).
    var signpostName: String {
        switch self {
        case .start: "start"
        case .adjust: "adjust"
        case .set: "set"
        case .cancel: "cancel"
        }
    }
}
