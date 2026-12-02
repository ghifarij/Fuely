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

    @Test func ringCentreShowsTodayAndTheGoalInLitres() {
        let progress = WatchProgress(totalML: 1290, goalML: 2400)
        #expect(progress.totalText == "1.2 L")
        #expect(progress.goalText == "of 2.4 L")
        #expect(WatchProgress(totalML: 0, goalML: 2400).totalText == "0.0 L")
        #expect(WatchProgress(totalML: 3150, goalML: 2000).goalText == "of 2.0 L")
    }

    @Test func ringAccessibilityValueReadsLikeTheCentre() {
        #expect(WatchProgress(totalML: 1290, goalML: 2400).accessibilityValue
                == "1.2 of 2.4 liters today, 54 percent")
        #expect(WatchProgress(totalML: 3100, goalML: 2400).accessibilityValue
                == "3.1 of 2.4 liters today, 129 percent")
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

    @Test func undoBarNamesTheDrinkJustLogged() {
        #expect(WatchCopy.undoBarTitle(400) == "400 ml · Undo")
        #expect(WatchCopy.undoLabel(400) == "Logged 400 milliliters. Undo")
        #expect(WatchCopy.undoLabel(1000) == "Logged 1 liter. Undo")
        #expect(WatchCopy.loggedAnnouncement(400) == "Logged 400 milliliters")
    }

    // MARK: Presets and the Custom editor (AW2, AW3)

    @Test func presetsAreTheSixFixedAmounts() {
        #expect(WatchPresets.presetsML == [150, 200, 250, 300, 400, 500])
        #expect(WatchPresets.presetsML.allSatisfy { CrownAmount.rangeML.contains($0) })
    }

    @Test func presetsStayAllSixEvenWhenOneEqualsTheDefault() {
        let presets = WatchPresets(context: WatchContext(goalML: 2400, defaultAmountML: 250))
        #expect(presets.customStartML == 250)
        #expect(presets.presetsML == [150, 200, 250, 300, 400, 500])
    }

    @Test func customEditorStartsAtTheIPhoneDefaultOrTheFallback() {
        #expect(WatchPresets(context: WatchContext(goalML: 2400, defaultAmountML: 400)).customStartML == 400)
        #expect(WatchPresets(context: .fallback).customStartML == 250)
    }

    @Test func customStartIsSnappedAndClampedLikeTheCrown() {
        func start(_ ml: Int) -> Int { WatchPresets(context: WatchContext(goalML: 2400, defaultAmountML: ml)).customStartML }
        #expect(start(330) == 350)
        #expect(start(320) == 300)
        #expect(start(10) == 50)
        #expect(start(0) == 50)
        #expect(start(-100) == 50)
        #expect(start(1000) == 1000)
        #expect(start(2000) == 1000)
    }

    @Test func editorStartsAtTheDefault() {
        let presets = WatchPresets(context: WatchContext(goalML: 2400, defaultAmountML: 1000))
        #expect(presets.editorStart == CrownAmount(defaultML: 1000))
        #expect(presets.editorStart.isAtMaximum)
    }

    @Test func loggingCopy() {
        #expect(WatchCopy.presetLabel(250) == "Log 250 milliliters")
        #expect(WatchCopy.presetLabel(1000) == "Log 1 liter")
        #expect(WatchCopy.customTitle == "Custom")
        #expect(WatchCopy.customLabel == "Custom amount")
        #expect(WatchCopy.editorLogLabel(400) == "Log 400 milliliters")
    }
}
