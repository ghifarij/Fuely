import FuelyCore

/// The "Launch to Today" signpost interval: from `FuelyApp.init` to the first time the Today screen
/// appears (see `docs/PERFORMANCE.md`). Measures nothing else and changes no behaviour.
@MainActor
enum LaunchSignpost {
    private static var interval: FuelySignpost.Interval?
    private static var isFinished = false

    static func begin() {
        guard interval == nil, !isFinished else { return }
        interval = FuelySignpost.begin("Launch to Today")
    }

    static func todayDidAppear() {
        guard let interval else { return }
        FuelySignpost.end(interval)
        self.interval = nil
        isFinished = true
    }
}
