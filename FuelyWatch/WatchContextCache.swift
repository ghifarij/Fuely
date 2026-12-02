import Foundation
import FuelyCore

/// The last `WatchContext` received from the iPhone (DECISIONS AW6), kept in the watch's
/// `UserDefaults`. Missing or unreadable → `WatchContext.fallback` (2400 ml / 250 ml).
struct WatchContextCache {
    private static let key = "watchContext"
    let defaults: UserDefaults?

    func load() -> WatchContext {
        guard let data = defaults?.data(forKey: Self.key),
              let context = try? JSONDecoder().decode(WatchContext.self, from: data) else { return .fallback }
        return context
    }

    func save(_ context: WatchContext) {
        guard let data = try? JSONEncoder().encode(context) else { return }
        defaults?.set(data, forKey: Self.key)
    }
}
