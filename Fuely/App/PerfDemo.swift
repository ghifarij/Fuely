#if DEBUG
import FuelyCore
import Foundation

/// Debug-only sample data for UI performance tests and simulator checks; compiled out of Release.
/// Launch with `-FuelyPerfDemo standard|largeLog`:
/// - `standard`: today's preview data (`PreviewData.onTrack`) in a throwaway store plus the preview
///   HealthKit fake with weeks of history (Week, Day detail).
/// - `largeLog`: the same store plus a year of synced drinks kept locally (8 a day), and no HealthKit,
///   so nothing prunes them: the store-only path with a big water log.
/// Never touches the App Group store, HealthKit or notifications; no permission prompts, no widget
/// reloads, onboarding done, and no weekly recap pop-up (the start date is today).
enum PerfDemo: String {
    case standard, largeLog

    /// The demo asked for by the launch arguments, or nil for a normal launch.
    static var current: PerfDemo? {
        UserDefaults.standard.string(forKey: "FuelyPerfDemo").flatMap(PerfDemo.init(rawValue:))
    }

    @MainActor
    func makeModel() -> AppModel {
        let calendar = PreviewData.calendar
        let now = PreviewData.now
        let store = PreviewData.store(.onTrack)
        try? store.updateSettings {
            $0.hasCompletedOnboarding = true
            $0.onboardingCompletedAt = now
            $0.weightKG = 70
        }
        if self == .largeLog {
            let today = calendar.startOfDay(for: now)
            let amounts = [250, 300, 200, 500, 250, 350, 150, 400]
            var entries: [WaterEntry] = []
            for dayOffset in 1...365 {
                guard let day = calendar.date(byAdding: .day, value: -dayOffset, to: today) else { continue }
                for (index, amount) in amounts.enumerated() {
                    let date = day.addingTimeInterval(TimeInterval((7 + index * 2) * 3600))
                    entries.append(WaterEntry(date: date, amountML: amount, healthKitSampleID: UUID(), syncedAt: date))
                }
            }
            try? store.updateWaterLog { log in
                log = WaterLog(entries: log.entries + entries, pending: log.pending)
            }
        }
        let healthKit: (any HealthKitClient)? = self == .standard ? PerfDemoHealthKit(history: PreviewHealthKit()) : nil
        return AppModel(store: store, healthKit: healthKit, calendar: calendar, now: { now }, reloadsWidgets: false,
                        asksSystemPermissions: false)
    }
}

/// The preview HealthKit fake plus the drinks Fuely saves during the run, so a Health refresh keeps
/// today's drinks (the preview fake alone forgets them and the refresh would drop them).
nonisolated final class PerfDemoHealthKit: HealthKitClient, @unchecked Sendable {
    private let history: PreviewHealthKit
    private let lock = NSLock()
    private var saved: [UUID: WaterEntry] = [:]

    init(history: PreviewHealthKit) {
        self.history = history
    }

    func requestAuthorization() async throws {}
    func waterWriteAccess() -> HealthAccessStatus { .allowed }

    func waterEntries(in interval: DateInterval) async throws -> [WaterEntry] {
        let own = lock.withLock { saved.values.filter { interval.contains($0.date) } }
        return try await history.waterEntries(in: interval) + own
    }

    func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
        try await history.sleepSamples(in: interval)
    }

    func workouts(in interval: DateInterval) async throws -> [WorkoutSample] {
        try await history.workouts(in: interval)
    }

    func saveWater(_ entry: WaterEntry) async throws -> UUID {
        let sampleID = UUID()
        lock.withLock {
            var stored = entry
            stored.source = .fuely
            stored.healthKitSampleID = sampleID
            saved[entry.id] = saved[entry.id] ?? stored
        }
        return sampleID
    }

    func deleteWater(entryID: UUID) async throws {
        _ = lock.withLock { saved.removeValue(forKey: entryID) }
    }
}
#endif
