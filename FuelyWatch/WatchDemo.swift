#if DEBUG
import Foundation
import FuelyCore

/// Fake states for simulator screenshots (Debug builds only; never touches HealthKit, and the iPhone only
/// with `-FuelyWatchDemoPhone`).
/// Launch with `-FuelyWatchDemoState empty|partial|over|scrolled|undo|logged|undone|editor|denied|unavailable|permission`,
/// optionally `-FuelyWatchDemoAmount <ml>` for the iPhone's default amount (where the crown editor
/// starts) and `-FuelyWatchDemoPhone YES` to also start WatchConnectivity (a paired-simulator smoke
/// test of the context and the nudges).
struct WatchDemo {
    enum State: String {
        case empty, partial, over, undo, denied, unavailable, permission
        /// Logs one drink, then undoes it (both nudges).
        case undone
        /// The main screen scrolled down to the presets.
        case scrolled
        /// Scrolled to the presets after tapping 400: the tile's checkmark and the "Undo" button
        /// (held on screen, like `undo`).
        case logged
        /// The Custom crown editor pushed.
        case editor
    }

    let state: State
    let amountML: Int?
    let connectsPhone: Bool

    /// The demo asked for by the launch arguments, or nil for a normal launch.
    static var current: WatchDemo? {
        let defaults = UserDefaults.standard
        guard let raw = defaults.string(forKey: "FuelyWatchDemoState"), let state = State(rawValue: raw) else {
            return nil
        }
        let amount = defaults.integer(forKey: "FuelyWatchDemoAmount")
        return WatchDemo(state: state, amountML: amount > 0 ? amount : nil,
                         connectsPhone: defaults.bool(forKey: "FuelyWatchDemoPhone"))
    }

    /// In-memory Health for the state (nil = HealthKit unavailable).
    var health: (any WatchWaterHealth)? {
        switch state {
        case .empty: DemoWatchHealth(access: .allowed, loggedML: 0)
        case .partial, .undo, .logged, .undone, .scrolled, .editor: DemoWatchHealth(access: .allowed, loggedML: 1200)
        case .over: DemoWatchHealth(access: .allowed, loggedML: 3100)
        case .denied: DemoWatchHealth(access: .denied, loggedML: 0)
        case .permission: DemoWatchHealth(access: .notDetermined, loggedML: 0)
        case .unavailable: nil
        }
    }

    var context: WatchContext {
        WatchContext(goalML: WatchContext.fallback.goalML,
                     defaultAmountML: amountML ?? WatchContext.fallback.defaultAmountML)
    }

    /// Runs after the model exists: `undo` logs one drink (a 250 ml preset) so Undo shows; `undone`
    /// then undoes it; `logged` taps the 400 preset; `scrolled` scrolls to the presets; `editor` pushes
    /// the Custom editor. `undo` and `logged` keep their feedback on screen for the screenshot.
    @MainActor
    func start(_ model: WatchModel) {
        if connectsPhone { WatchPhoneConnector.shared.start(model: model) }
        switch state {
        case .scrolled:
            Task {
                try? await Task.sleep(for: .seconds(1))
                model.scroll(to: .presets)
            }
            return
        case .editor:
            Task {
                try? await Task.sleep(for: .seconds(1))
                model.path = [.custom]
            }
            return
        case .logged:
            model.demoHoldsFeedback = true
            Task {
                try? await Task.sleep(for: .seconds(1))
                model.scroll(to: .presets)
                try? await Task.sleep(for: .seconds(1))
                model.logPreset(400)
            }
            return
        case .undo:
            model.demoHoldsFeedback = true
        case .undone:
            break
        default:
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(1))
            await model.log(amountML: 250)
            guard state == .undone, case .undo(let id) = model.button else { return }
            try? await Task.sleep(for: .seconds(2))
            await model.undo(entryID: id)
        }
    }
}

/// Water kept in memory for `WatchDemo`; saves and deletes change the total.
private final class DemoWatchHealth: WatchWaterHealth, @unchecked Sendable {
    private let lock = NSLock()
    private let access: HealthAccessStatus
    private var entries: [WaterEntry]

    init(access: HealthAccessStatus, loggedML: Int) {
        self.access = access
        let start = Calendar.current.startOfDay(for: Date())
        entries = loggedML > 0 ? [WaterEntry(date: start, amountML: loggedML)] : []
    }

    func requestWaterAuthorization() async throws {}
    func waterWriteAccess() -> HealthAccessStatus { access }

    func waterEntries(in interval: DateInterval) async throws -> [WaterEntry] {
        lock.withLock { entries.filter { interval.contains($0.date) } }
    }

    func saveWater(_ entry: WaterEntry) async throws -> UUID {
        lock.withLock { entries.append(entry) }
        return entry.id
    }

    func deleteWater(entryID: UUID) async throws {
        lock.withLock { entries.removeAll { $0.id == entryID } }
    }

    func waterChanges() -> AsyncStream<Void> { AsyncStream { _ in } }
}
#endif
