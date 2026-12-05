import Foundation
import FuelyCore
import XCTest

/// The app's heavier core work with a fake HealthKit (docs/PERFORMANCE.md): sleep scoring, the Week
/// screen's history, the weekly recap refresh and the HealthKit push queue.
///
/// Not part of the normal test run: only the FuelyPerformance scheme runs this target.
final class AppPerformanceTests: XCTestCase {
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

    private var metrics: [any XCTMetric] { [XCTClockMetric(), XCTCPUMetric(), XCTMemoryMetric()] }

    private var options: XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = 5
        return options
    }

    // MARK: Sleep score

    /// Today's score from 14 nights of Watch-style samples (`HealthSync.refresh` reads 15 days).
    func testSleepScoreFourteenNights() {
        let samples = PerfFixture.sleepSamples(nights: 14)
        PerfFixture.report("sleep samples for 14 nights=\(samples.count)")
        measure(metrics: metrics, options: options) {
            _ = SleepScoring.score(forNightEndingOn: PerfFixture.now, samples: samples, calendar: PerfFixture.calendar)
        }
    }

    /// A week's 7 scores from 7 + 15 nights (what `WeekHistory.make` does).
    func testSleepScoresForAWeek() {
        let samples = PerfFixture.sleepSamples(nights: 22)
        let days = (0..<7).map { PerfFixture.day(-6 + $0) }
        measure(metrics: metrics, options: options) {
            _ = SleepScoring.scores(forSleepDays: days, samples: samples, calendar: PerfFixture.calendar)
        }
    }

    // MARK: Week history (Week screen, Day detail)

    /// Loading this week and the 11 before it (the Week switcher's range) with a fake HealthKit;
    /// the store holds a week of drinks (the normal, pruned size).
    func testWeekHistoryTwelveWeeks() throws { try measureWeeks(.week) }

    /// The same with 3 years of drinks still in the local log (`WeekHistory.make` filters the whole
    /// log per day).
    func testWeekHistoryTwelveWeeksThreeYearLog() throws { try measureWeeks(.threeYears) }

    private func measureWeeks(_ size: HistorySize) throws {
        let store = try makeStore(size)
        let loader = WeekHistoryLoader(store: store, healthKit: PerfHealthKit(days: 7 * 12 + 15),
                                       calendar: PerfFixture.calendar)
        measure(metrics: metrics, options: options) {
            _ = try? PerfFixture.wait {
                for week in 0..<12 {
                    let date = PerfFixture.day(-7 * week)
                    _ = try await loader.load(weekContaining: date, now: PerfFixture.now)
                }
                return true
            }
        }
    }

    /// One week (what opening the Week screen or a Day detail costs, minus SwiftUI).
    func testWeekHistoryOneWeek() throws {
        let store = try makeStore(.week)
        let loader = WeekHistoryLoader(store: store, healthKit: PerfHealthKit(days: 22), calendar: PerfFixture.calendar)
        measure(metrics: metrics, options: options) {
            _ = try? PerfFixture.wait {
                try await loader.load(weekContaining: PerfFixture.now, now: PerfFixture.now).week.days.count
            }
        }
    }

    // MARK: Weekly recap

    /// The first open after 12 finished weeks without recaps: 12 week loads + 12 saves.
    func testWeeklyRecapRefreshTwelveWeeks() throws {
        let store = try makeStore(.week)
        let service = WeeklyRecapService(store: store,
                                         loader: WeekHistoryLoader(store: store, healthKit: PerfHealthKit(days: 7 * 14),
                                                                   calendar: PerfFixture.calendar),
                                         calendar: PerfFixture.calendar, locale: Locale(identifier: "en_US_POSIX"))
        let options = options
        options.invocationOptions = [.manuallyStart, .manuallyStop]
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTStorageMetric()], options: options) {
            try? store.updateWeeklyRecaps { $0 = WeeklyRecapArchive() }
            startMeasuring()
            _ = try? PerfFixture.wait { try await service.refresh(now: PerfFixture.now)?.week }
            stopMeasuring()
        }
    }

    // MARK: HealthKit push queue

    /// Every app open pushes the queue. With Health access off each queued save fails, and each
    /// failure rewrites the whole water log. 1 week of unsynced drinks (~55 jobs).
    func testPushPendingHealthDeniedWeek() throws { try measurePushDenied(days: 7) }

    /// The same with 4 weeks of unsynced drinks (~220 jobs): shows how it scales.
    func testPushPendingHealthDeniedFourWeeks() throws { try measurePushDenied(days: 28) }

    private func measurePushDenied(days: Int) throws {
        let store = FuelyStore(directory: FileManager.default.temporaryDirectory
            .appending(path: "FuelyPerf-\(UUID().uuidString)", directoryHint: .isDirectory))
        stores.append(store)
        let log = PerfFixture.waterLog(days: days, allPending: true)
        try store.updateWaterLog { $0 = log }
        PerfFixture.report("push denied days=\(days) pendingJobs=\(log.pending.count)")
        let sync = HealthSync(store: store, healthKit: PerfHealthKit(days: 1, denied: true), calendar: PerfFixture.calendar)
        measure(metrics: [XCTClockMetric(), XCTCPUMetric(), XCTStorageMetric()], options: options) {
            _ = try? PerfFixture.wait { await sync.pushPending().remaining }
        }
    }
}
