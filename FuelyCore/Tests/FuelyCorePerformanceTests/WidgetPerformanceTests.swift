import Foundation
import FuelyCore
import XCTest

/// What one widget picker tap costs in the widget process (docs/PERFORMANCE.md): the intent writes
/// the draft, then `reloadAllTimelines` makes each of the 5 widget kinds load the store and build a
/// timeline until midnight. Synthetic data at three history sizes (`HistorySize`).
///
/// Not part of the normal test run: only the FuelyPerformance scheme runs this target.
final class WidgetPerformanceTests: XCTestCase {
    /// Widget kinds that reload on every `reloadAllTimelines`: Text, Line, Rings, Circle, Home.
    static let widgetKinds = 5

    private var stores: [FuelyStore] = []

    override func tearDown() {
        stores.forEach(PerfFixture.remove)
        stores = []
        super.tearDown()
    }

    private func makeStore(_ size: HistorySize, allPending: Bool = false) throws -> FuelyStore {
        let store = try PerfFixture.makeStore(size, allPending: allPending)
        stores.append(store)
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
        let state = try WidgetTimelineState.load(from: store)
        let sizes = PerfFixture.fileSizes(store)
        let total = sizes.reduce(0) { $0 + $1.bytes }
        PerfFixture.report("size=\(size.label) entries=\(state.waterLog.entries.count) pending=\(state.waterLog.pending.count) "
            + "files=" + sizes.map { "\($0.name):\($0.bytes)B" }.joined(separator: ",") + " total=\(PerfFixture.kilobytes(total))")
        measure(metrics: readMetrics, options: options) {
            _ = try? WidgetTimelineState.load(from: store)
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
            _ = try? store.waterDraft()
        }
    }

    // MARK: One widget timeline (load + entries until midnight), and 5 of them (reloadAllTimelines)

    func testTimelineWeek() throws { try measureTimelines(.week, count: 1) }
    func testTimelineYear() throws { try measureTimelines(.year, count: 1) }
    func testTimelineThreeYears() throws { try measureTimelines(.threeYears, count: 1) }
    func testReloadAllWeek() throws { try measureTimelines(.week, count: Self.widgetKinds) }
    func testReloadAllYear() throws { try measureTimelines(.year, count: Self.widgetKinds) }
    func testReloadAllThreeYears() throws { try measureTimelines(.threeYears, count: Self.widgetKinds) }

    /// The timeline build without the store load (summaries only), 3 years: how much is CPU work
    /// over the in-memory log.
    func testTimelineEntriesOnlyThreeYears() throws {
        let store = try makeStore(.threeYears)
        let state = try WidgetTimelineState.load(from: store)
        measure(metrics: readMetrics, options: options) {
            _ = state.timelineMoments(now: PerfFixture.now, calendar: PerfFixture.calendar)
        }
    }

    private func measureTimelines(_ size: HistorySize, count: Int) throws {
        let store = try makeStore(size)
        let entries = try WidgetTimelineState.load(from: store)
            .timelineMoments(now: PerfFixture.now, calendar: PerfFixture.calendar).count
        PerfFixture.report("size=\(size.label) timelines=\(count) entriesPerTimeline=\(entries)")
        measure(metrics: readMetrics, options: options) {
            for _ in 0..<count {
                guard let state = try? WidgetTimelineState.load(from: store) else { continue }
                _ = state.timelineMoments(now: PerfFixture.now, calendar: PerfFixture.calendar)
            }
        }
    }

    // MARK: Picker taps (the intent's work before the reload)

    func testDraftStart() throws {
        let store = try makeStore(.week)
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTStorageMetric()], options: options) {
            _ = try? WaterDraftAction.apply(.start, store: store, now: PerfFixture.now, reload: false)
        }
    }

    func testDraftAdjust() throws {
        let store = try makeStore(.week)
        try WaterDraftAction.apply(.start, store: store, now: PerfFixture.now, reload: false)
        var delta = 50
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTStorageMetric()], options: options) {
            _ = try? WaterDraftAction.apply(.adjust(delta), store: store, now: PerfFixture.now, reload: false)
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
            _ = try? WaterDraftAction.apply(.start, store: store, now: now, reload: false)
            startMeasuring()
            _ = try? PerfFixture.wait {
                guard let amount = try WaterDraftAction.takeCommit(store: store, now: now) else { return 0 }
                try await WaterLogService(store: store, healthKit: nil, calendar: calendar).log(amountML: amount, at: now)
                await ReminderScheduler(store: store, center: PerfNotificationCenter(), calendar: calendar)
                    .rescheduleQuietly(now: now)
                return try store.todaySummary(now: now, calendar: calendar).water.totalML
            }
            stopMeasuring()
        }
    }
}
