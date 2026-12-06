import Foundation

/// The amount being picked in a widget before it is logged (DECISIONS W6b).
///
/// Idle = no draft (or a stale one). Tapping (+) starts a draft at the Settings widget amount;
/// on the Home Screen −/+ step it by 50 ml and presets set it (the lock screen picker only shows
/// the amount); ✓ logs it and ✕ drops it. Nothing is logged before ✓.
/// A draft lasts `lifetime` after the last tap, then every widget reads it as Idle again.
///
/// The Home Screen and the lock screen each have their own draft (`Slot`): (+) on the Home Screen
/// opens only the Home Screen picker, never the lock screen's, and vice versa; ✓ / ✕ close only
/// their own side. Widgets on the same side share one draft (all lock screen widgets show the
/// picker together, as do a small and a medium Home Screen widget). A Button intent can't learn
/// which placed widget it came from, so the view passes its slot (from the widget kind) to it.
public struct WaterDraft: Codable, Sendable, Hashable {
    /// The amount to log, inside `SettingsLimits.widgetDraftML`.
    public var amountML: Int
    /// When editing started, or the last tap that changed it; the draft expires `lifetime` later.
    public var startedAt: Date

    /// How long the picker stays open without a tap: about 2 minutes.
    public static let lifetime: TimeInterval = 120
    /// The preset chips on the medium Home Screen widget.
    public static let presetsML = [150, 250, 500]

    public init(amountML: Int, startedAt: Date) {
        self.amountML = amountML
        self.startedAt = startedAt
    }

    /// A new draft at the Settings widget amount (W6, W6a), clamped to the picker range.
    public static func start(settings: FuelySettings, now: Date) -> WaterDraft {
        WaterDraft(amountML: clamp(LogWaterAction.widgetAmountML(settings: settings)), startedAt: now)
    }

    public var expiresAt: Date { startedAt.addingTimeInterval(Self.lifetime) }

    /// Still editing at `date`. A draft dated in the future (clock moved back) counts as stale, so
    /// a widget can never get stuck in the picker.
    public func isActive(at date: Date) -> Bool {
        startedAt <= date && date < expiresAt
    }

    /// `draft` if it is still active at `date`, else nil (Idle).
    public static func active(_ draft: WaterDraft?, at date: Date) -> WaterDraft? {
        guard let draft, draft.isActive(at: date) else { return nil }
        return draft
    }

    public static func clamp(_ amountML: Int) -> Int {
        SettingsLimits.clamp(amountML, SettingsLimits.widgetDraftML)
    }

    /// −/+ by `delta`, landing on the 50 ml grid and inside the range.
    public func adjusted(by delta: Int) -> WaterDraft {
        let step = SettingsLimits.widgetDraftStepML
        var amount = amountML
        if amount % step != 0 {
            // Off the grid: the first step goes to the neighbouring grid value in that direction.
            let below = (amount / step) * step
            amount = delta > 0 ? below + step : (delta < 0 ? below : amount)
        } else {
            amount += delta
        }
        var copy = self
        copy.amountML = Self.clamp(amount)
        return copy
    }

    public var canDecrease: Bool { amountML > SettingsLimits.widgetDraftML.lowerBound }
    public var canIncrease: Bool { amountML < SettingsLimits.widgetDraftML.upperBound }

    /// What a picker button does.
    public enum Change: Sendable, Hashable {
        /// (+) on an Idle widget: open the picker at the Settings amount.
        case start
        /// − / + (Home Screen pickers only; the lock screen picker has no − / +).
        case adjust(Int)
        /// A preset chip (medium Home Screen widget).
        case set(Int)
        /// ✕.
        case cancel
    }

    /// The draft after `change` at `now`; nil = Idle. Edits on a stale or missing draft do nothing
    /// (the widget simply redraws Idle). Every edit restarts the 2 minutes.
    public static func apply(_ change: Change, to draft: WaterDraft?, settings: FuelySettings, now: Date) -> WaterDraft? {
        if change == .start { return start(settings: settings, now: now) }
        guard var current = active(draft, at: now) else { return nil }
        switch change {
        case .start, .cancel:
            return nil
        case .adjust(let delta):
            current = current.adjusted(by: delta)
        case .set(let amount):
            current.amountML = clamp(amount)
        }
        current.startedAt = now
        return current
    }

    /// The amount ✓ should log: the active draft's, or nil (stale / no draft: log nothing).
    public static func amountToCommit(_ draft: WaterDraft?, now: Date) -> Int? {
        active(draft, at: now)?.amountML
    }
}

extension WaterDraft {
    /// Which picker a draft belongs to: the Home Screen's or the lock screen's.
    /// The raw values are stored in the App Group and passed to the widget intents: never change them.
    public enum Slot: String, Codable, CaseIterable, Sendable {
        /// Fuely Home, small and medium.
        case home
        /// Fuely Line, Fuely Rings and Fuely Circle.
        case lockScreen

        /// The slot of a widget kind; nil for a widget without a picker (Fuely Text).
        public init?(kind: String) {
            switch kind {
            case FuelyWidgetKind.home: self = .home
            case FuelyWidgetKind.line, FuelyWidgetKind.rings, FuelyWidgetKind.circle: self = .lockScreen
            default: return nil
            }
        }

        /// The widget kinds that show this slot's picker, reloaded after a picker change in it.
        public var kinds: [String] {
            switch self {
            case .home: [FuelyWidgetKind.home]
            case .lockScreen: [FuelyWidgetKind.line, FuelyWidgetKind.rings, FuelyWidgetKind.circle]
            }
        }
    }
}

/// The Home Screen and lock screen picker drafts, by `WaterDraft.Slot` (the `water-drafts.json`
/// App Group file).
/// Unknown slots and fields from a newer version are kept out of the way, never an error.
public struct WaterDrafts: Codable, Sendable, Hashable {
    private var drafts: [String: WaterDraft]

    public init() {
        drafts = [:]
    }

    public subscript(slot: WaterDraft.Slot) -> WaterDraft? {
        get { drafts[slot.rawValue] }
        set { drafts[slot.rawValue] = newValue }
    }

    private enum CodingKeys: String, CodingKey {
        case drafts
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        drafts = try c.decodeIfPresent([String: WaterDraft].self, forKey: .drafts) ?? [:]
    }
}
