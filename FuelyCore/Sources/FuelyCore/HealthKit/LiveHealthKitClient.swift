import Foundation
import HealthKit
import OSLog

public enum HealthKitClientError: Error, Sendable, Equatable {
    /// HealthKit is not available on this device.
    case unavailable
}

/// `HealthKitClient` backed by `HKHealthStore`. The only file in FuelyCore that talks to HealthKit.
/// Create it only in the app process: the widget extension links HealthKit through FuelyCore but has
/// no entitlement and never calls it.
public struct LiveHealthKitClient: HealthKitClient {
    private let healthStore: HKHealthStore

    public init(healthStore: HKHealthStore = HKHealthStore()) {
        self.healthStore = healthStore
    }

    public static var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private static let waterType = HKQuantityType(.dietaryWater)
    private static let sleepType = HKCategoryType(.sleepAnalysis)
    private static let milliliters = HKUnit.literUnit(with: .milli)

    public func requestAuthorization() async throws {
        try ensureAvailable()
        try await healthStore.requestAuthorization(
            toShare: [Self.waterType],
            read: [Self.waterType, Self.sleepType, HKObjectType.workoutType()]
        )
    }

    /// The watch app's request (DECISIONS AW7): read + write water only, no sleep or workouts.
    public func requestWaterAuthorization() async throws {
        try ensureAvailable()
        try await healthStore.requestAuthorization(toShare: [Self.waterType], read: [Self.waterType])
    }

    /// Yields whenever water samples change in this device's HealthKit store (and once right after
    /// it starts). Runs an `HKObserverQuery` until the stream's consumer stops iterating.
    public func waterChanges() -> AsyncStream<Void> {
        let store = healthStore
        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let query = HKObserverQuery(sampleType: Self.waterType, predicate: nil) { _, completion, error in
                if error == nil { continuation.yield() }
                completion()
            }
            store.execute(query)
            continuation.onTermination = { _ in store.stop(query) }
        }
    }

    public func waterWriteAccess() -> HealthAccessStatus {
        guard Self.isAvailable else { return .unavailable }
        switch healthStore.authorizationStatus(for: Self.waterType) {
        case .sharingAuthorized: return .allowed
        case .sharingDenied: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    public func waterEntries(in interval: DateInterval) async throws -> [WaterEntry] {
        try ensureAvailable()
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.waterType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        let samples = try await descriptor.result(for: healthStore)
        let ownBundleID = HKSource.default().bundleIdentifier
        return samples.map { sample in
            let amount = Int(sample.quantity.doubleValue(for: Self.milliliters).rounded())
            let source = sample.sourceRevision.source
            // The iPhone app's and the watch app's samples are both Fuely's (AW5); id = sync id.
            if WaterSampleOwnership.isFuelyOwned(sourceBundleID: source.bundleIdentifier, ownBundleID: ownBundleID) {
                let syncID = (sample.metadata?[HKMetadataKeySyncIdentifier] as? String).flatMap(UUID.init(uuidString:))
                return WaterEntry(id: syncID ?? sample.uuid, date: sample.startDate, amountML: amount,
                                  source: .fuely, healthKitSampleID: sample.uuid)
            }
            return WaterEntry(id: sample.uuid, date: sample.startDate, amountML: amount,
                              source: .external(name: source.name), healthKitSampleID: sample.uuid)
        }
    }

    public func sleepSamples(in interval: DateInterval) async throws -> [SleepSample] {
        try ensureAvailable()
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: [])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: Self.sleepType, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: healthStore).compactMap { sample in
            let revision = sample.sourceRevision
            let source = SleepSampleSource(bundleIdentifier: revision.source.bundleIdentifier,
                                           isAppleWatch: revision.productType?.hasPrefix("Watch") ?? false,
                                           name: revision.source.name)
            return Self.stage(rawValue: sample.value).map {
                SleepSample(start: sample.startDate, end: sample.endDate, stage: $0, source: source)
            }
        }
    }

    public func workouts(in interval: DateInterval) async throws -> [WorkoutSample] {
        try ensureAvailable()
        let predicate = HKQuery.predicateForSamples(withStart: interval.start, end: interval.end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: healthStore).map {
            WorkoutSample(start: $0.startDate, end: $0.endDate, duration: $0.duration)
        }
    }

    public func saveWater(_ entry: WaterEntry) async throws -> UUID {
        try ensureAvailable()
        let sample = HKQuantitySample(
            type: Self.waterType,
            quantity: HKQuantity(unit: Self.milliliters, doubleValue: Double(entry.amountML)),
            start: entry.date,
            end: entry.date,
            metadata: [
                // A sample with this sync identifier and the same (or a higher) version already
                // stored makes HealthKit keep that one and drop the new sample, so a retried save
                // (e.g. after a crash) never duplicates.
                HKMetadataKeySyncIdentifier: entry.id.uuidString,
                HKMetadataKeySyncVersion: WaterSampleOwnership.healthKitSyncVersion,
            ]
        )
        try await healthStore.save(sample)
        // On a retry `sample` was not stored; report the stored sample's id when it can be read.
        return (try? await storedWaterSampleID(entryID: entry.id)) ?? sample.uuid
    }

    private func storedWaterSampleID(entryID: UUID) async throws -> UUID? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.waterType, predicate: ownSamplePredicate(entryID: entryID))],
            sortDescriptors: [],
            limit: 1
        )
        return try await descriptor.result(for: healthStore).first?.uuid
    }

    private func ownSamplePredicate(entryID: UUID) -> NSPredicate {
        NSCompoundPredicate(andPredicateWithSubpredicates: [
            HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [entryID.uuidString]),
            HKQuery.predicateForObjects(from: HKSource.default()),
        ])
    }

    public func deleteWater(entryID: UUID) async throws {
        try ensureAvailable()
        _ = try await healthStore.deleteObjects(of: Self.waterType, predicate: ownSamplePredicate(entryID: entryID))
        await deleteCompanionWater(entryID: entryID)
    }

    /// Also deletes the entry's sample written by Fuely's other app (on the iPhone: the watch app's
    /// sample, DECISIONS AW5). Best effort: Apple documents that an app can delete only the objects
    /// it saved (`HKHealthStore.delete(_:)`) and says nothing about its companion app's samples, so
    /// a refusal is logged and ignored (the local delete stands; Health keeps the sample).
    /// TODO(AW5): verify on device whether the iPhone app may delete its watch app's samples; if
    /// not, a watch-written entry deleted on the iPhone stays in Health and on the watch.
    private func deleteCompanionWater(entryID: UUID) async {
        let ownBundleID = HKSource.default().bundleIdentifier
        let others = WaterSampleOwnership.fuelyBundleIDs(ownBundleID: ownBundleID).subtracting([ownBundleID])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: Self.waterType, predicate: HKQuery.predicateForObjects(
                withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [entryID.uuidString]))],
            sortDescriptors: []
        )
        do {
            let samples = try await descriptor.result(for: healthStore)
                .filter { others.contains($0.sourceRevision.source.bundleIdentifier) }
            guard !samples.isEmpty else { return }
            try await healthStore.delete(samples)
        } catch {
            Self.log.notice("Companion water sample not deleted: \(error.localizedDescription)")
        }
    }

    private static let log = Logger(subsystem: "com.afgaghifari.fuely", category: "HealthKit")

    private func ensureAvailable() throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthKitClientError.unavailable }
    }

    static func stage(rawValue: Int) -> SleepStage? {
        switch HKCategoryValueSleepAnalysis(rawValue: rawValue) {
        case .inBed: .inBed
        case .awake: .awake
        case .asleepUnspecified: .asleepUnspecified
        case .asleepCore: .asleepCore
        case .asleepDeep: .asleepDeep
        case .asleepREM: .asleepREM
        default: nil
        }
    }
}
