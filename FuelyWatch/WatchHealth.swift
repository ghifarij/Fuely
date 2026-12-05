import Foundation
import FuelyCore

/// The HealthKit calls the watch app makes (water only, DECISIONS AW7), behind a protocol so
/// previews can run without HealthKit.
protocol WatchWaterHealth: Sendable {
    /// Asks for read + write access to water only.
    func requestWaterAuthorization() async throws
    func waterWriteAccess() -> HealthAccessStatus
    /// Every water sample that started in `interval`, from all sources (W4).
    func waterEntries(in interval: DateInterval) async throws -> [WaterEntry]
    /// Saves a sample whose sync identifier is the entry id (AW4).
    func saveWater(_ entry: WaterEntry) async throws -> UUID
    /// Deletes the watch's own sample for `entryID`.
    func deleteWater(entryID: UUID) async throws
    /// Yields whenever water changes in the watch's HealthKit store.
    func waterChanges() -> AsyncStream<Void>
}

extension LiveHealthKitClient: WatchWaterHealth {}

/// Health for previews: a fixed amount already logged, access allowed.
struct PreviewWatchHealth: WatchWaterHealth {
    var access: HealthAccessStatus = .allowed
    var loggedML = 1200

    func requestWaterAuthorization() async throws {}
    func waterWriteAccess() -> HealthAccessStatus { access }
    func waterEntries(in interval: DateInterval) async throws -> [WaterEntry] {
        [WaterEntry(date: interval.start, amountML: loggedML)]
    }
    func saveWater(_ entry: WaterEntry) async throws -> UUID { UUID() }
    func deleteWater(entryID: UUID) async throws {}
    func waterChanges() -> AsyncStream<Void> { AsyncStream { $0.finish() } }
}
