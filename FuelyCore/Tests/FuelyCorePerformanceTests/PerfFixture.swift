import Foundation
import FuelyCore
import HealthKit
import XCTest

/// How much history the synthetic store holds. Synced Fuely entries are normally pruned after
/// `HealthSync.localRetentionDays` (7) by every Health refresh, so `week` is the realistic size;
/// `year` and `threeYears` are what the log grows to when that refresh never completes (e.g. Health
/// sync failing for a long time).
enum HistorySize: Int, CaseIterable, Sendable {
    case week = 7
    case year = 365
    case threeYears = 1095

    var days: Int { rawValue }
    var label: String {
        switch self {
        case .week: "1 week"
        case .year: "1 year"
        case .threeYears: "3 years"
        }
    }
}

/// Synthetic, non-personal data for the performance tests: a fixed calendar (UTC), a fixed
/// Wednesday morning as "now", ~8 drinks a day, a few deleted drinks (tombstones) and the last
/// day's drinks still queued for HealthKit.
enum PerfFixture {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    /// Wednesday 4 March 2026, 08:00 UTC: a morning, so the widget timeline runs to midnight.
    static let now: Date = calendar.date(from: DateComponents(year: 2026, month: 3, day: 4, hour: 8))!
    static var today: Date { calendar.startOfDay(for: now) }

    static let drinkAmounts = [250, 300, 200, 500, 250, 350, 150, 400]
    /// One drink in this many is deleted (tombstoned).
    static let deletedEvery = 30
    /// Drinks from the last day are still waiting for HealthKit (pending saves).
    static let pendingDays = 1

    static func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: today)!
    }

    /// The water log for `days` past days plus today's drinks before `now`.
    static func waterLog(days: Int, allPending: Bool = false) -> WaterLog {
        var entries: [WaterEntry] = []
        var pending: [PendingWaterSync] = []
        let pendingStart = day(-pendingDays)
        for offset in stride(from: -days, through: 0, by: 1) {
            let start = day(offset)
            for (index, amount) in drinkAmounts.enumerated() {
                let date = start.addingTimeInterval(TimeInterval(6 * 3600 + index * 2 * 3600))
                guard date < now else { continue }
                if allPending || date >= pendingStart {
                    let entry = WaterEntry(date: date, amountML: amount)
                    entries.append(entry)
                    pending.append(PendingWaterSync(kind: .save, entryID: entry.id, enqueuedAt: date))
                } else {
                    entries.append(WaterEntry(date: date, amountML: amount, healthKitSampleID: UUID(),
                                              syncedAt: date.addingTimeInterval(5)))
                }
            }
        }
        var log = WaterLog(entries: entries, pending: pending)
        // Tombstones: every 30th drink deleted a minute after it was logged. Their HealthKit deletes
        // went through, except on the pending day.
        for (index, entry) in entries.enumerated() where index % deletedEvery == deletedEvery - 1 {
            log.delete(entryID: entry.id, enqueuedAt: entry.date.addingTimeInterval(60))
        }
        for job in log.pending where job.kind == .delete && job.enqueuedAt < pendingStart {
            log.complete(job.id)
        }
        return log
    }

    static var settings: FuelySettings {
        var settings = FuelySettings.default
        settings.hasCompletedOnboarding = true
        settings.onboardingCompletedAt = day(-7 * 13)
        settings.weightKG = 70
        return settings
    }

    /// What the app saved at its last Health refresh (this morning).
    static var snapshot: HealthSnapshot {
        let monday = WorkoutAggregation.weekStart(containing: now, calendar: calendar)
        let workouts = [0, 1].map { offset in
            let start = calendar.date(byAdding: .day, value: offset, to: monday)!.addingTimeInterval(7 * 3600)
            return WorkoutSample(start: start, end: start.addingTimeInterval(45 * 60), duration: 45 * 60)
        }
        return HealthSnapshot(refreshedAt: now.addingTimeInterval(-15 * 60), externalWaterML: 300, sleepScore: 80,
                              workouts: workouts)
    }

    /// The picker is open: the user is tapping −/+ right now.
    static var activeDraft: WaterDraft { WaterDraft(amountML: 300, startedAt: now) }
    /// The side whose picker is open (a picker tap reloads only that side's kinds).
    static let draftSlot = WaterDraft.Slot.lockScreen

    /// A store in a new temporary directory with settings, the water log, the snapshot and an open draft.
    static func makeStore(_ size: HistorySize, allPending: Bool = false) throws -> FuelyStore {
        let store = FuelyStore(directory: FileManager.default.temporaryDirectory
            .appending(path: "FuelyPerf-\(UUID().uuidString)", directoryHint: .isDirectory))
        let settings = settings
        try store.saveSettings(settings)
        let log = waterLog(days: size.days, allPending: allPending)
        try store.updateWaterLog { $0 = log }
        try store.saveHealthSnapshot(snapshot)
        try store.updateWaterDraft(in: draftSlot) { $0 = activeDraft }
        return store
    }

    static func remove(_ store: FuelyStore) {
        try? FileManager.default.removeItem(at: store.directory)
    }

    /// "water-log.json 123.4 KB, …" for the files in the store.
    static func fileSizes(_ store: FuelyStore) -> [(name: String, bytes: Int)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: store.directory, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        return files.map { url in
            (url.lastPathComponent, (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        .sorted { $0.name < $1.name }
    }

    // MARK: Sleep

    static let watch = SleepSampleSource(bundleIdentifier: "com.apple.health.perf", isAppleWatch: true)

    /// Watch-style staged samples for each night ending on the mornings from `day(-nights + 1)` to
    /// today: in bed 23:00 ± a bit, ~7.5 h of core/deep/REM in 30 min blocks, two short wake-ups.
    static func sleepSamples(nights: Int) -> [SleepSample] {
        var samples: [SleepSample] = []
        let stages: [SleepStage] = [.asleepCore, .asleepDeep, .asleepCore, .asleepREM]
        for offset in stride(from: -nights + 1, through: 0, by: 1) {
            let morning = day(offset)
            var start = morning.addingTimeInterval(TimeInterval(-60 * 60 + (offset % 3) * 10 * 60))
            let end = morning.addingTimeInterval(6.5 * 3600)
            var block = 0
            while start < end {
                let next = min(start.addingTimeInterval(30 * 60), end)
                let stage: SleepStage = (block == 5 || block == 11) ? .awake : stages[block % stages.count]
                samples.append(SleepSample(start: start, end: next, stage: stage, source: watch))
                start = next
                block += 1
            }
        }
        return samples
    }

    // MARK: Waiting for async work inside `measure`

    /// Runs `body` to completion on the cooperative pool and returns its result. `measure` blocks
    /// are synchronous.
    static func wait<T: Sendable>(_ body: @escaping @Sendable () async throws -> T) throws -> T {
        let box = ResultBox<T>()
        let semaphore = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                box.result = .success(try await body())
            } catch {
                box.result = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        return try box.result!.get()
    }

    private final class ResultBox<T>: @unchecked Sendable {
        var result: Result<T, any Error>?
    }

    /// Prints a line the docs' baseline table is read from: `[FuelyPerf] …`.
    static func report(_ line: String) {
        print("[FuelyPerf] \(line)")
    }

    static func kilobytes(_ bytes: Int) -> String {
        String(format: "%.1f KB", Double(bytes) / 1024)
    }
}

/// HealthKit stand-in with synthetic history: 8 Fuely drinks + 1 other-app drink a day, staged
/// sleep every night and 3 workouts a week. `denied` makes every write fail like Health access off.
struct PerfHealthKit: HealthKitClient {
    let water: [WaterEntry]
    let sleep: [SleepSample]
    let workouts: [WorkoutSample]
    var denied = false

    init(days: Int, denied: Bool = false) {
        var water: [WaterEntry] = []
        var workouts: [WorkoutSample] = []
        for offset in stride(from: -days, through: 0, by: 1) {
            let start = PerfFixture.day(offset)
            for (index, amount) in PerfFixture.drinkAmounts.enumerated() {
                let date = start.addingTimeInterval(TimeInterval(6 * 3600 + index * 2 * 3600))
                water.append(WaterEntry(date: date, amountML: amount, source: .fuely, healthKitSampleID: UUID()))
            }
            water.append(WaterEntry(date: start.addingTimeInterval(12.5 * 3600), amountML: 300,
                                    source: .external(name: "Other App")))
            if offset % 7 == 0 || offset % 7 == -2 || offset % 7 == -4 {
                let begin = start.addingTimeInterval(7 * 3600)
                workouts.append(WorkoutSample(start: begin, end: begin.addingTimeInterval(50 * 60), duration: 50 * 60))
            }
        }
        self.water = water.filter { $0.date < PerfFixture.now }
        self.sleep = PerfFixture.sleepSamples(nights: days + 1)
        self.workouts = workouts.filter { $0.start < PerfFixture.now }
        self.denied = denied
    }

    func requestAuthorization() async throws {}

    func waterEntries(in interval: DateInterval) async throws -> [WaterEntry] {
        water.filter { $0.date >= interval.start && $0.date < interval.end }
    }

    func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
        sleep.filter { $0.end > interval.start && $0.start < interval.end }
    }

    func workouts(in interval: DateInterval) async throws -> [WorkoutSample] {
        workouts.filter { $0.start >= interval.start && $0.start < interval.end }
    }

    func saveWater(_ entry: WaterEntry) async throws -> UUID {
        if denied { throw HKError(.errorAuthorizationDenied) }
        return UUID()
    }

    func deleteWater(entryID: UUID) async throws {
        if denied { throw HKError(.errorAuthorizationDenied) }
    }
}

/// Notification center stand-in: allowed, nothing pending, adds are dropped.
struct PerfNotificationCenter: NotificationScheduling {
    func permission() async -> NotificationPermission { .allowed }
    func pendingRequestIDs() async -> [String] { [] }
    func removePendingRequests(ids: [String]) async {}
    func add(_ reminder: PlannedReminder) async throws {}
}
