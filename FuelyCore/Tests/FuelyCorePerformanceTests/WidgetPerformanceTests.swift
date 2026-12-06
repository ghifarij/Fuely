import Foundation
import FuelyCore
import XCTest

/// What one widget picker tap costs in the widget process (docs/PERFORMANCE.md): the intent writes
/// its side's draft (Home Screen or lock screen), then only that side's kinds reload, load the store
/// and build a timeline (picker open: now + expiry). ✓ and other logging reload every kind, which then
/// build the Idle timeline (about the next hour). Synthetic data at three history sizes (`HistorySize`).
///
/// Not part of the normal test run: only the FuelyPerformance scheme runs this target.
final class WidgetPerformanceTests: XCTestCase {
    /// Widget kinds that reload after a log (`reloadAllTimelines`): Text, Line, Rings, Circle, Home.
    static let allKinds = FuelyWidgetKind.all.count
    /// Widget kinds that reload after a lock screen picker tap (the larger side): Line, Rings, Circle.
    static let pickerKinds = WaterDraft.Slot.lockScreen.kinds.count

    private var stores: [FuelyStore] = []

    override func tearDown() {
        stores.forEach(PerfFixture.remove)
        stores = []
        super.tearDown()
    }

    /// The fixture's store has the picker open (`PerfFixture.activeDraft`); `idle` removes the draft.
    private func makeStore(_ size: HistorySize, idle: Bool = false) throws -> FuelyStore {
        let store = try PerfFixture.makeStore(size)
        stores.append(store)
        if idle { try store.updateWaterDraft(in: PerfFixture.draftSlot) { $0 = nil } }
        return store
    }

    private var readMetrics: [any XCTMetric] { [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()] }

    private var options: XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        return options
    }

    // MARK: Store load (settings + water log + snapshot + draft), as each timeline does it

    func testStoreLoadWeek() throws { try measureStoreLoad(.week) }
    func testStoreLoadYear() throws { try measureStoreLoad(.year) }
    func testStoreLoadThreeYears() throws { try measureStoreLoad(.threeYears) }

    private func measureStoreLoad(_ size: HistorySize) throws {
        let store = try makeStore(size)
        let state = try WidgetTimelineState.load(from: store, slot: PerfFixture.draftSlot)
        let sizes = PerfFixture.fileSizes(store)
        let total = sizes.reduce(0) { $0 + $1.bytes }
        PerfFixture.report("size=\(size.label) entries=\(state.waterLog.entries.count) pending=\(state.waterLog.pending.count) "
            + "files=" + sizes.map { "\($0.name):\($0.bytes)B" }.joined(separator: ",") + " total=\(PerfFixture.kilobytes(total))")
        measure(metrics: readMetrics, options: options) {
            _ = try? WidgetTimelineState.load(from: store, slot: PerfFixture.draftSlot)
        }
    }

    /// The water log alone, without `NSFileCoordinator`: separates JSON decoding from coordination.
    func testWaterLogDecodeOnlyThreeYears() throws {
        let store = try makeStore(.threeYears)
        let url = store.directory.appending(path: "water-log.json")
        measure(metrics: readMetrics, options: options) {
            _ = try? JSONDecoder().decode(WaterLog.self, from: Data(contentsOf: url))
        }
    }

    /// Coordinated reads of the four tiny files only (no water log): the fixed cost per timeline.
    func testSmallFilesLoadOnly() throws {
        let store = try makeStore(.week)
        measure(metrics: readMetrics, options: options) {
            _ = try? store.settings()
            _ = try? store.healthSnapshot()
            _ = try? store.waterDraft(in: PerfFixture.draftSlot)
        }
    }

    // MARK: One widget timeline (load + entries), picker open and Idle

    /// Picker open (what a picker tap reloads): now + the expiry.
    func testTimelineWeek() throws { try measureTimelines(.week, count: 1) }
    func testTimelineYear() throws { try measureTimelines(.year, count: 1) }
    func testTimelineThreeYears() throws { try measureTimelines(.threeYears, count: 1) }
    /// Idle (after ✓ / ✕, or any other reload): every 15 min for about the next hour, then one more date.
    func testTimelineIdleWeek() throws { try measureTimelines(.week, count: 1, idle: true) }
    func testTimelineIdleYear() throws { try measureTimelines(.year, count: 1, idle: true) }
    func testTimelineIdleThreeYears() throws { try measureTimelines(.threeYears, count: 1, idle: true) }

    // MARK: One picker tap's reload (the lock screen kinds, picker open) and one log's (5 kinds, Idle)

    func testPickerTapReloadWeek() throws { try measureTimelines(.week, count: Self.pickerKinds) }
    func testPickerTapReloadYear() throws { try measureTimelines(.year, count: Self.pickerKinds) }
    func testPickerTapReloadThreeYears() throws { try measureTimelines(.threeYears, count: Self.pickerKinds) }
    func testReloadAllIdleWeek() throws { try measureTimelines(.week, count: Self.allKinds, idle: true) }
    func testReloadAllIdleYear() throws { try measureTimelines(.year, count: Self.allKinds, idle: true) }
    func testReloadAllIdleThreeYears() throws { try measureTimelines(.threeYears, count: Self.allKinds, idle: true) }

    /// The timeline build without the store load (summaries only), 3 years: how much is CPU work
    /// over the in-memory log. Picker open, then Idle.
    func testTimelineEntriesOnlyThreeYears() throws { try measureEntriesOnly(idle: false) }
    func testTimelineEntriesOnlyIdleThreeYears() throws { try measureEntriesOnly(idle: true) }

    private func measureEntriesOnly(idle: Bool) throws {
        let store = try makeStore(.threeYears, idle: idle)
        let state = try WidgetTimelineState.load(from: store, slot: PerfFixture.draftSlot)
        measure(metrics: readMetrics, options: options) {
            _ = state.timelineMoments(now: PerfFixture.now, calendar: PerfFixture.calendar)
        }
    }

    private func measureTimelines(_ size: HistorySize, count: Int, idle: Bool = false) throws {
        let store = try makeStore(size, idle: idle)
        let entries = try WidgetTimelineState.load(from: store, slot: PerfFixture.draftSlot)
            .timelineMoments(now: PerfFixture.now, calendar: PerfFixture.calendar).count
        PerfFixture.report("size=\(size.label) timelines=\(count) picker=\(idle ? "closed" : "open") "
            + "entriesPerTimeline=\(entries) entriesPerReload=\(entries * count)")
        // Picker open: just now and the expiry (was one entry every 15 min until midnight, 59 here).
        // Idle: about an hour (was every 15 min until midnight, 59 here; 1–3 s to render on the phone).
        if !idle { XCTAssertEqual(entries, 2) } else { XCTAssertEqual(entries, 6) }
        measure(metrics: readMetrics, options: options) {
            for _ in 0..<count {
                guard let state = try? WidgetTimelineState.load(from: store, slot: PerfFixture.draftSlot) else { continue }
                _ = state.timelineMoments(now: PerfFixture.now, calendar: PerfFixture.calendar)
            }
        }
    }

    // MARK: Picker taps (the intent's work before the reload)

    func testDraftStart() throws {
        let store = try makeStore(.week)
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTStorageMetric()], options: options) {
            _ = try? WaterDraftAction.apply(.start, in: PerfFixture.draftSlot, store: store, now: PerfFixture.now, reload: false)
        }
    }

    func testDraftAdjust() throws {
        let store = try makeStore(.week)
        try WaterDraftAction.apply(.start, in: PerfFixture.draftSlot, store: store, now: PerfFixture.now, reload: false)
        var delta = 50
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTStorageMetric()], options: options) {
            _ = try? WaterDraftAction.apply(.adjust(delta), in: PerfFixture.draftSlot, store: store, now: PerfFixture.now, reload: false)
            delta = -delta
        }
    }

    // MARK: ✓ commit without HealthKit (what the widget process does; HealthKit is the app's job)

    func testCommitWeek() throws { try measureCommit(.week) }
    func testCommitYear() throws { try measureCommit(.year) }
    func testCommitThreeYears() throws { try measureCommit(.threeYears) }

    /// `WaterDraftAction.commit` → `LogWaterAction.perform` with the store passed in: take the draft,
    /// log to the store (no HealthKit in the widget process), reschedule reminders from the store,
    /// read today's summary. Excludes the WidgetKit reload and the real notification center.
    private func measureCommit(_ size: HistorySize) throws {
        let store = try makeStore(size)
        let calendar = PerfFixture.calendar
        let options = options
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric(), XCTStorageMetric()], options: options) {
            let now = PerfFixture.now
            _ = try? WaterDraftAction.apply(.start, in: PerfFixture.draftSlot, store: store, now: now, reload: false)
            startMeasuring()
            _ = try? PerfFixture.wait {
                guard let amount = try WaterDraftAction.takeCommit(in: PerfFixture.draftSlot, store: store, now: now) else { return 0 }
                try await WaterLogService(store: store, healthKit: nil, calendar: calendar).log(amountML: amount, at: now)
                await ReminderScheduler(store: store, center: PerfNotificationCenter(), calendar: calendar)
                    .rescheduleQuietly(now: now)
                return try store.todaySummary(now: now, calendar: calendar).water.totalML
            }
            stopMeasuring()
        }
    }
}
