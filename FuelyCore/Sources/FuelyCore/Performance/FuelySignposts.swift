import Foundation
import OSLog

/// The one signposter for performance work (see `docs/PERFORMANCE.md`). Intervals show up in
/// Instruments (os_signpost / Points of Interest) under subsystem `com.afgaghifari.fuely`, category
/// "Performance", and UI performance tests read them with `XCTOSSignpostMetric`.
///
/// Cheap enough to ship in Release: names are static strings, and the optional messages are only
/// formatted while a tool is recording. Never put health values or other personal data in a message.
public enum FuelySignpost {
    public static let subsystem = "com.afgaghifari.fuely"
    public static let category = "Performance"

    public static let signposter = OSSignposter(subsystem: subsystem, category: category)

    /// Runs `body` inside a signpost interval called `name`.
    @discardableResult
    public static func interval<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        try signposter.withIntervalSignpost(name, id: signposter.makeSignpostID(), around: body)
    }

    /// Runs `body` inside a signpost interval with a short, non-personal detail (e.g. a file name).
    @discardableResult
    public static func interval<T>(_ name: StaticString, _ detail: @autoclosure @escaping () -> String,
                                   _ body: () throws -> T) rethrows -> T {
        try signposter.withIntervalSignpost(name, id: signposter.makeSignpostID(), "\(detail(), privacy: .public)",
                                            around: body)
    }

    /// Starts an interval for async work; end it with `end(_:)` (e.g. in a `defer`).
    public static func begin(_ name: StaticString) -> Interval {
        Interval(name: name, state: signposter.beginInterval(name, id: signposter.makeSignpostID()))
    }

    /// Starts an interval for async work with a short, non-personal detail (a widget family,
    /// a file name).
    public static func begin(_ name: StaticString, _ detail: @autoclosure @escaping () -> String) -> Interval {
        Interval(name: name, state: signposter.beginInterval(name, id: signposter.makeSignpostID(),
                                                             "\(detail(), privacy: .public)"))
    }

    public static func end(_ interval: Interval) {
        signposter.endInterval(interval.name, interval.state)
    }

    /// An open signpost interval.
    public struct Interval: Sendable {
        let name: StaticString
        let state: OSSignpostIntervalState
    }
}
