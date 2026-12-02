import Foundation
import Testing
@testable import FuelyCore

/// The watch screen's pure parts (DECISIONS AW2, AW6, AW7).
@Suite struct WatchScreenTests {
    private let calendar = Calendar.test()

    @Test func todayRunsFromLocalMidnightToTheNext() {
        let now = calendar.at(2026, 12, 2, 0, 0, 1)
        let today = WatchToday.interval(containing: now, calendar: calendar)
        #expect(today.start == calendar.at(2026, 12, 2))
        #expect(today.end == calendar.at(2026, 12, 3))
        #expect(WatchToday.nextMidnight(after: calendar.at(2026, 12, 2, 23, 59), calendar: calendar)
                == calendar.at(2026, 12, 3))
    }

    @Test func todayFollowsTheCalendarsTimeZone() {
        let tokyo = Calendar.test("Asia/Tokyo")
        let now = tokyo.at(2026, 12, 2, 8)
        #expect(WatchToday.interval(containing: now, calendar: tokyo).start == tokyo.at(2026, 12, 2))
    }

    @Test func totalCountsEverySourceAndIgnoresNegatives() {
        let date = calendar.at(2026, 12, 2, 9)
        let entries = [
            WaterEntry(date: date, amountML: 250),
            WaterEntry(date: date, amountML: 330, source: .external(name: "Other")),
            WaterEntry(date: date, amountML: -10),
        ]
        #expect(WatchToday.totalML(of: entries) == 580)
        #expect(WatchToday.totalML(of: []) == 0)
    }

    @Test func progressCanPassTheGoal() {
        #expect(WatchProgress(totalML: 1200, goalML: 2400).fraction == 0.5)
        #expect(WatchProgress(totalML: 3600, goalML: 2400).fraction == 1.5)
        #expect(WatchProgress(totalML: 500, goalML: 0).fraction == 0)
        #expect(WatchProgress(totalML: -5, goalML: 2400).totalML == 0)
    }

    @Test func progressText() {
        let progress = WatchProgress(totalML: 1290, goalML: 2400)
        #expect(progress.totalText == "1.2 / 2.4 L")
        #expect(progress.accessibilityValue == "1.29 liters of 2.4 liters, 54 percent")
        #expect(WatchProgress(totalML: 0, goalML: 2400).totalText == "0.0 / 2.4 L")
    }

    @Test func accessFromHealthStatus() {
        #expect(WatchHealthAccess(.allowed) == .ready)
        #expect(WatchHealthAccess(.notDetermined) == .needsPermission)
        #expect(WatchHealthAccess(.denied) == .denied)
        #expect(WatchHealthAccess(.unavailable) == .unavailable)
        #expect(WatchHealthAccess.ready.canLog)
        #expect(!WatchHealthAccess.needsPermission.canLog)
        #expect(!WatchHealthAccess.denied.canLog)
        #expect(!WatchHealthAccess.unavailable.canLog)
    }

    @Test func deniedOrUnavailableExplainsWhereToEnableAccess() throws {
        #expect(WatchCopy.accessMessage(.ready) == nil)
        #expect(WatchCopy.accessMessage(.needsPermission) == nil)
        let denied = try #require(WatchCopy.accessMessage(.denied))
        #expect(denied.body.contains("Health → Data Access & Devices → Fuely"))
        #expect(denied.body.contains("Watch app"))
        #expect(WatchCopy.accessMessage(.unavailable) != nil)
    }

    @Test func buttonLabels() {
        #expect(WatchCopy.buttonLabel(.log, amountML: 250) == "Log 250 milliliters of water")
        #expect(WatchCopy.buttonLabel(.undo(UUID()), amountML: 1000) == "Undo 1 liter of water")
    }
}
