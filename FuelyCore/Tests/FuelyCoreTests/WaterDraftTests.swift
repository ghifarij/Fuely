import Foundation
import Testing
@testable import FuelyCore

/// The in-widget amount picker (DECISIONS W6b).
@Suite struct WaterDraftTests {
    let cal = Calendar.test()
    var now: Date { cal.at(2026, 11, 9, 14) }

    private func settings(widgetAmount: Int = 250) -> FuelySettings {
        var settings = FuelySettings.default
        settings.widgetAmountML = widgetAmount
        return settings
    }

    @Test func limitsSitNextToSettingsLimits() {
        #expect(SettingsLimits.widgetDraftML == 50...1000)
        #expect(SettingsLimits.widgetDraftStepML == 50)
        #expect(WaterDraft.lifetime == 120)
    }

    // MARK: Start

    @Test func startUsesTheSettingsWidgetAmount() {
        let draft = WaterDraft.start(settings: settings(widgetAmount: 350), now: now)
        #expect(draft == WaterDraft(amountML: 350, startedAt: now))
    }

    @Test func startClampsTheAmountIntoTheDraftRange() {
        #expect(WaterDraft.start(settings: settings(widgetAmount: 10), now: now).amountML == 50)
        #expect(WaterDraft.start(settings: settings(widgetAmount: 9000), now: now).amountML == 1000)
    }

    // MARK: Expiry

    @Test func activeForTwoMinutesThenStale() {
        let draft = WaterDraft(amountML: 250, startedAt: now)
        #expect(draft.expiresAt == now.addingTimeInterval(120))
        #expect(draft.isActive(at: now))
        #expect(draft.isActive(at: now.addingTimeInterval(119)))
        #expect(!draft.isActive(at: now.addingTimeInterval(120)))
        #expect(!draft.isActive(at: now.addingTimeInterval(3600)))
    }

    @Test func aDraftFromTheFutureIsStale() {
        // Clock moved back (or a corrupted file): never stay stuck in editing.
        let draft = WaterDraft(amountML: 250, startedAt: now.addingTimeInterval(600))
        #expect(!draft.isActive(at: now))
    }

    @Test func activeFiltersStaleDrafts() {
        let draft = WaterDraft(amountML: 250, startedAt: now)
        #expect(WaterDraft.active(draft, at: now.addingTimeInterval(60)) == draft)
        #expect(WaterDraft.active(draft, at: now.addingTimeInterval(121)) == nil)
        #expect(WaterDraft.active(nil, at: now) == nil)
    }

    // MARK: Step / clamp / set

    @Test func adjustStepsAndClamps() {
        let draft = WaterDraft(amountML: 250, startedAt: now)
        #expect(draft.adjusted(by: 50).amountML == 300)
        #expect(draft.adjusted(by: -50).amountML == 200)
        #expect(WaterDraft(amountML: 50, startedAt: now).adjusted(by: -50).amountML == 50)
        #expect(WaterDraft(amountML: 1000, startedAt: now).adjusted(by: 50).amountML == 1000)
        #expect(WaterDraft(amountML: 950, startedAt: now).adjusted(by: 50).amountML == 1000)
    }

    @Test func adjustSnapsOffGridAmountsToTheStep() {
        // A Settings amount can only be a multiple of 50, but a stored file might not be.
        #expect(WaterDraft(amountML: 230, startedAt: now).adjusted(by: 50).amountML == 250)
        #expect(WaterDraft(amountML: 230, startedAt: now).adjusted(by: -50).amountML == 200)
    }

    @Test func clampRange() {
        #expect(WaterDraft.clamp(0) == 50)
        #expect(WaterDraft.clamp(-100) == 50)
        #expect(WaterDraft.clamp(1050) == 1000)
        #expect(WaterDraft.clamp(2000) == 1000)
        #expect(WaterDraft.clamp(1000) == 1000)
        #expect(WaterDraft.clamp(400) == 400)
    }

    @Test func canStepTellsTheButtonsWhenToDim() {
        #expect(!WaterDraft(amountML: 50, startedAt: now).canDecrease)
        #expect(WaterDraft(amountML: 50, startedAt: now).canIncrease)
        #expect(!WaterDraft(amountML: 1000, startedAt: now).canIncrease)
        #expect(WaterDraft(amountML: 950, startedAt: now).canIncrease)
        #expect(WaterDraft(amountML: 250, startedAt: now).canDecrease)
    }

    // MARK: Presets

    @Test func presets() {
        #expect(WaterDraft.presetsML == [150, 250, 500])
    }

    // MARK: Changes (what each widget button does)

    @Test func startFromIdle() {
        let draft = WaterDraft.apply(.start, to: nil, settings: settings(), now: now)
        #expect(draft == WaterDraft(amountML: 250, startedAt: now))
    }

    @Test func startWhileEditingRestartsFromTheSettingsAmount() {
        let old = WaterDraft(amountML: 800, startedAt: now.addingTimeInterval(-30))
        #expect(WaterDraft.apply(.start, to: old, settings: settings(), now: now) == WaterDraft(amountML: 250, startedAt: now))
    }

    @Test func eachTapRestartsTheTwoMinutes() {
        let old = WaterDraft(amountML: 250, startedAt: now.addingTimeInterval(-100))
        let later = now
        #expect(WaterDraft.apply(.adjust(50), to: old, settings: settings(), now: later) == WaterDraft(amountML: 300, startedAt: later))
        #expect(WaterDraft.apply(.set(500), to: old, settings: settings(), now: later) == WaterDraft(amountML: 500, startedAt: later))
    }

    @Test func setClamps() {
        let draft = WaterDraft(amountML: 250, startedAt: now)
        #expect(WaterDraft.apply(.set(5000), to: draft, settings: settings(), now: now)?.amountML == 1000)
        #expect(WaterDraft.apply(.set(0), to: draft, settings: settings(), now: now)?.amountML == 50)
    }

    @Test func cancelReturnsToIdle() {
        let draft = WaterDraft(amountML: 250, startedAt: now)
        #expect(WaterDraft.apply(.cancel, to: draft, settings: settings(), now: now) == nil)
        #expect(WaterDraft.apply(.cancel, to: nil, settings: settings(), now: now) == nil)
    }

    @Test func editsOnAStaleOrMissingDraftAreIdle() {
        let stale = WaterDraft(amountML: 250, startedAt: now.addingTimeInterval(-121))
        for change in [WaterDraft.Change.adjust(50), .adjust(-50), .set(500)] {
            #expect(WaterDraft.apply(change, to: stale, settings: settings(), now: now) == nil)
            #expect(WaterDraft.apply(change, to: nil, settings: settings(), now: now) == nil)
        }
    }

    // MARK: Commit

    @Test func commitLogsTheActiveDraftAmount() {
        let draft = WaterDraft(amountML: 400, startedAt: now)
        #expect(WaterDraft.amountToCommit(draft, now: now.addingTimeInterval(30)) == 400)
    }

    @Test func commitOnAStaleOrMissingDraftLogsNothing() {
        let stale = WaterDraft(amountML: 400, startedAt: now.addingTimeInterval(-121))
        #expect(WaterDraft.amountToCommit(stale, now: now) == nil)
        #expect(WaterDraft.amountToCommit(nil, now: now) == nil)
    }

    // MARK: Codable

    @Test func roundTripsThroughJSON() throws {
        let draft = WaterDraft(amountML: 300, startedAt: now)
        let data = try JSONEncoder().encode(draft)
        #expect(try JSONDecoder().decode(WaterDraft.self, from: data) == draft)
    }
}

/// The drafts in the App Group store and the work behind the picker's intents. The Home Screen
/// and the lock screen (`WaterDraft.Slot`) have separate pickers: a tap on one side never opens or
/// closes the other.
@Suite struct WaterDraftStoreTests {
    let cal = Calendar.test()
    let store = makeTempStore()
    var now: Date { cal.at(2026, 11, 9, 14) }

    @Test func noDraftByDefault() throws {
        for slot in WaterDraft.Slot.allCases {
            #expect(try store.waterDraft(in: slot) == nil)
            #expect(try store.activeWaterDraft(in: slot, now: now) == nil)
        }
    }

    @Test func applyWritesAndClearsTheDraft() throws {
        let started = try WaterDraftAction.apply(.start, in: .home, store: store, now: now, reload: false)
        #expect(started == WaterDraft(amountML: 250, startedAt: now))
        #expect(try store.waterDraft(in: .home) == started)

        let bigger = try WaterDraftAction.apply(.adjust(50), in: .home, store: store,
                                                now: now.addingTimeInterval(5), reload: false)
        #expect(bigger?.amountML == 300)
        #expect(try store.activeWaterDraft(in: .home, now: now.addingTimeInterval(10))?.amountML == 300)

        #expect(try WaterDraftAction.apply(.cancel, in: .home, store: store,
                                           now: now.addingTimeInterval(10), reload: false) == nil)
        #expect(try store.waterDraft(in: .home) == nil)
        #expect(try store.waterLog().entries.isEmpty)
    }

    @Test func startingTheHomeScreenPickerLeavesTheLockScreenIdle() throws {
        // The bug: (+) on the Home Screen widget opened the lock screen pickers too.
        try WaterDraftAction.apply(.start, in: .home, store: store, now: now, reload: false)
        #expect(try store.activeWaterDraft(in: .home, now: now) != nil)
        #expect(try store.activeWaterDraft(in: .lockScreen, now: now) == nil)
    }

    @Test func startingTheLockScreenPickerLeavesTheHomeScreenIdle() throws {
        try WaterDraftAction.apply(.start, in: .lockScreen, store: store, now: now, reload: false)
        #expect(try store.activeWaterDraft(in: .lockScreen, now: now) != nil)
        #expect(try store.activeWaterDraft(in: .home, now: now) == nil)
    }

    @Test func editsOnOneSideDoNotTouchTheOther() throws {
        try WaterDraftAction.apply(.start, in: .home, store: store, now: now, reload: false)
        try WaterDraftAction.apply(.start, in: .lockScreen, store: store, now: now, reload: false)
        try WaterDraftAction.apply(.adjust(100), in: .home, store: store, now: now, reload: false)
        // A Home Screen −/+ doesn't change the lock screen amount.
        #expect(try store.waterDraft(in: .lockScreen)?.amountML == 250)
        #expect(try store.waterDraft(in: .home)?.amountML == 350)
    }

    @Test func editsOnAnIdleSideStayIdle() throws {
        try WaterDraftAction.apply(.start, in: .home, store: store, now: now, reload: false)
        #expect(try WaterDraftAction.apply(.adjust(50), in: .lockScreen, store: store, now: now, reload: false) == nil)
        #expect(try store.waterDraft(in: .lockScreen) == nil)
    }

    @Test func cancelClosesOnlyItsOwnSide() throws {
        try WaterDraftAction.apply(.start, in: .home, store: store, now: now, reload: false)
        try WaterDraftAction.apply(.start, in: .lockScreen, store: store, now: now, reload: false)
        try WaterDraftAction.apply(.cancel, in: .lockScreen, store: store, now: now, reload: false)
        #expect(try store.waterDraft(in: .lockScreen) == nil)
        #expect(try store.activeWaterDraft(in: .home, now: now) != nil)
    }

    @Test func commitConsumesOnlyItsOwnSide() throws {
        try store.updateWaterDraft(in: .home) { $0 = WaterDraft(amountML: 400, startedAt: now) }
        try store.updateWaterDraft(in: .lockScreen) { $0 = WaterDraft(amountML: 250, startedAt: now) }
        #expect(try WaterDraftAction.takeCommit(in: .home, store: store, now: now) == 400)
        #expect(try store.waterDraft(in: .home) == nil)
        #expect(try store.waterDraft(in: .lockScreen)?.amountML == 250)
    }

    @Test func commitOnAClosedSideLogsNothingWhileTheOtherIsOpen() throws {
        try store.updateWaterDraft(in: .home) { $0 = WaterDraft(amountML: 400, startedAt: now) }
        #expect(try WaterDraftAction.takeCommit(in: .lockScreen, store: store, now: now) == nil)
        #expect(try store.waterDraft(in: .home)?.amountML == 400)
    }

    @Test func staleDraftsReadAsIdle() throws {
        try store.updateWaterDraft(in: .lockScreen) { $0 = WaterDraft(amountML: 250, startedAt: now) }
        #expect(try store.activeWaterDraft(in: .lockScreen, now: now.addingTimeInterval(121)) == nil)
    }

    @Test func startUsesTheStoredSettingsAmount() throws {
        try store.updateSettings { $0.widgetAmountML = 450 }
        #expect(try WaterDraftAction.apply(.start, in: .lockScreen, store: store, now: now, reload: false)?.amountML == 450)
    }

    @Test func commitTakesTheDraftAndClearsIt() throws {
        try store.updateWaterDraft(in: .home) { $0 = WaterDraft(amountML: 400, startedAt: now) }
        #expect(try WaterDraftAction.takeCommit(in: .home, store: store, now: now.addingTimeInterval(30)) == 400)
        #expect(try store.waterDraft(in: .home) == nil)
        // A second ✓ (double tap) logs nothing.
        #expect(try WaterDraftAction.takeCommit(in: .home, store: store, now: now.addingTimeInterval(31)) == nil)
    }

    @Test func commitOfAStaleDraftClearsItAndLogsNothing() throws {
        try store.updateWaterDraft(in: .home) { $0 = WaterDraft(amountML: 400, startedAt: now) }
        #expect(try WaterDraftAction.takeCommit(in: .home, store: store, now: now.addingTimeInterval(500)) == nil)
        #expect(try store.waterDraft(in: .home) == nil)
    }

    @Test func slotsComeFromTheWidgetKind() {
        #expect(WaterDraft.Slot(kind: FuelyWidgetKind.home) == .home)
        #expect(WaterDraft.Slot(kind: FuelyWidgetKind.line) == .lockScreen)
        #expect(WaterDraft.Slot(kind: FuelyWidgetKind.rings) == .lockScreen)
        #expect(WaterDraft.Slot(kind: FuelyWidgetKind.circle) == .lockScreen)
        #expect(WaterDraft.Slot(kind: FuelyWidgetKind.text) == nil)
    }

    @Test func aPickerTapReloadsOnlyItsSidesKinds() {
        #expect(WaterDraft.Slot.home.kinds == ["FuelyHome"])
        #expect(WaterDraft.Slot.lockScreen.kinds == ["FuelyLine", "FuelyRings", "FuelyCircle"])
        // Together they are exactly the widgets with a picker, each on one side.
        let kinds = WaterDraft.Slot.allCases.flatMap(\.kinds)
        #expect(Set(kinds) == Set(FuelyWidgetKind.picker))
        #expect(kinds.count == FuelyWidgetKind.picker.count)
        for kind in kinds { #expect(WaterDraft.Slot(kind: kind)?.kinds.contains(kind) == true) }
        // The raw values are stored on disk and passed to the widget intents: they never change.
        #expect(WaterDraft.Slot.allCases.map(\.rawValue) == ["home", "lockScreen"])
    }

    @Test func draftsFileKeepsBothSidesAndIgnoresUnknownSlots() throws {
        let json = #"{"drafts":{"home":{"amountML":300,"startedAt":0},"watch":{"amountML":100,"startedAt":0}},"future":1}"#
        let drafts = try JSONDecoder().decode(WaterDrafts.self, from: Data(json.utf8))
        #expect(drafts[.home]?.amountML == 300)
        #expect(drafts[.lockScreen] == nil)
        #expect(try JSONDecoder().decode(WaterDrafts.self, from: Data("{}".utf8)) == WaterDrafts())
    }
}
