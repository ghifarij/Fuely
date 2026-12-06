import AppIntents
import FuelyCore

// The widget amount picker's buttons (DECISIONS W6b): (+) opens it, − / + / presets change the
// amount (Home Screen only), ✓ logs, ✕ cancels. Each intent carries the slot of the widget it sits
// in (`WaterDraft.Slot` raw value: Home Screen or lock screen, from the view's `waterDraftSlot`
// environment), changes only that side's draft in the App Group store and reloads only that side's
// widgets (logic in FuelyCore `WaterDraftAction`), so a Home Screen tap never opens the lock
// screen picker. They
// run in the widget process and never open the app. Like `LogWaterIntent`, these are compiled into both the app and the widget
// extension, because iOS 26's linkd rejects intents declared in the FuelyCore package.
// Hidden from Shortcuts: they only make sense as widget buttons.

/// (+) on an Idle widget: show the picker at the Settings widget amount.
struct StartWaterDraftIntent: AppIntent {
    static var title: LocalizedStringResource { "Choose Water Amount" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Widget")
    var slot: String

    init() {}

    init(slot: WaterDraft.Slot?) {
        self.slot = slot?.rawValue ?? ""
    }

    func perform() async throws -> some IntentResult {
        guard let slot = WaterDraft.Slot(rawValue: slot) else { return .result() }
        try FuelySignpost.interval("Widget intent", "start") { try WaterDraftAction.apply(.start, in: slot) }
        return .result()
    }
}

/// − / + in the Home Screen picker.
struct AdjustWaterDraftIntent: AppIntent {
    static var title: LocalizedStringResource { "Change Water Amount" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Change (ml)")
    var deltaML: Int

    @Parameter(title: "Widget")
    var slot: String

    init() {}

    init(deltaML: Int, slot: WaterDraft.Slot?) {
        self.deltaML = deltaML
        self.slot = slot?.rawValue ?? ""
    }

    func perform() async throws -> some IntentResult {
        guard let slot = WaterDraft.Slot(rawValue: slot) else { return .result() }
        try FuelySignpost.interval("Widget intent", "adjust") { try WaterDraftAction.apply(.adjust(deltaML), in: slot) }
        return .result()
    }
}

/// A preset chip in the picker (medium Home Screen widget).
struct SetWaterDraftIntent: AppIntent {
    static var title: LocalizedStringResource { "Set Water Amount" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Amount (ml)")
    var amountML: Int

    @Parameter(title: "Widget")
    var slot: String

    init() {}

    init(amountML: Int, slot: WaterDraft.Slot?) {
        self.amountML = amountML
        self.slot = slot?.rawValue ?? ""
    }

    func perform() async throws -> some IntentResult {
        guard let slot = WaterDraft.Slot(rawValue: slot) else { return .result() }
        try FuelySignpost.interval("Widget intent", "set") { try WaterDraftAction.apply(.set(amountML), in: slot) }
        return .result()
    }
}

/// ✓: log the picked amount (App Group store first, HealthKit later) and close the picker.
/// A stale picker (older than ~2 min) logs nothing.
struct CommitWaterDraftIntent: AppIntent {
    static var title: LocalizedStringResource { "Log Chosen Water Amount" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Widget")
    var slot: String

    init() {}

    init(slot: WaterDraft.Slot?) {
        self.slot = slot?.rawValue ?? ""
    }

    func perform() async throws -> some IntentResult {
        guard let slot = WaterDraft.Slot(rawValue: slot) else { return .result() }
        let signpost = FuelySignpost.begin("Widget intent", "commit")
        defer { FuelySignpost.end(signpost) }
        try await WaterDraftAction.commit(in: slot)
        return .result()
    }
}

/// ✕: close the picker without logging.
struct CancelWaterDraftIntent: AppIntent {
    static var title: LocalizedStringResource { "Cancel Water Amount" }
    static var isDiscoverable: Bool { false }

    @Parameter(title: "Widget")
    var slot: String

    init() {}

    init(slot: WaterDraft.Slot?) {
        self.slot = slot?.rawValue ?? ""
    }

    func perform() async throws -> some IntentResult {
        guard let slot = WaterDraft.Slot(rawValue: slot) else { return .result() }
        try FuelySignpost.interval("Widget intent", "cancel") { try WaterDraftAction.apply(.cancel, in: slot) }
        return .result()
    }
}
