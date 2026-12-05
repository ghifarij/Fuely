import FuelyCore
import XCTest

/// UI performance tests (docs/PERFORMANCE.md): cold launch, launch → Today, Today → Week → Day
/// detail and scrolling the Week screen. The app runs with the Debug-only `-FuelyPerfDemo` launch
/// argument: sample data in a throwaway store, a fake HealthKit, no permission prompts and no
/// onboarding. Debug builds only (the argument is compiled out of Release).
///
/// Not part of the normal test run: only the FuelyPerformance scheme runs this target.
final class FuelyPerformanceUITests: XCTestCase {
    /// An interval of the app's `FuelySignpost`.
    private static func signpost(_ name: String) -> XCTOSSignpostMetric {
        XCTOSSignpostMetric(subsystem: FuelySignpost.subsystem, category: FuelySignpost.category, name: name)
    }

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    private func makeApp(_ demo: String = "standard") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-FuelyPerfDemo", demo]
        return app
    }

    private func options(_ iterations: Int = 5, manual: Bool = false) -> XCTMeasureOptions {
        let options = XCTMeasureOptions()
        options.iterationCount = iterations
        if manual { options.invocationOptions = [.manuallyStart, .manuallyStop] }
        return options
    }

    // MARK: Launch

    func testColdLaunch() {
        let app = makeApp()
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options()) {
            app.launch()
        }
    }

    /// Launch with a year of drinks in the local log and no HealthKit.
    func testColdLaunchLargeLog() {
        let app = makeApp("largeLog")
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options()) {
            app.launch()
        }
    }

    /// `FuelyApp.init` → Today's first `onAppear` (signpost "Launch to Today"), plus the open's
    /// refresh ("App refresh": Health refresh, reminders, recap check).
    func testLaunchToToday() {
        let app = makeApp()
        let metrics: [any XCTMetric] = [Self.signpost("Launch to Today"), Self.signpost("App refresh"),
                                        Self.signpost("Health refresh")]
        measure(metrics: metrics, options: options()) {
            app.launch()
            XCTAssertTrue(app.buttons["Week"].waitForExistence(timeout: 10))
        }
    }

    // MARK: Navigation

    /// Today → Week → Day detail (today), then back to Today outside the measurement.
    func testTodayToWeekToDayDetail() {
        let app = makeApp()
        app.launch()
        let weekButton = app.buttons["Week"]
        XCTAssertTrue(weekButton.waitForExistence(timeout: 10))
        let metrics: [any XCTMetric] = [XCTOSSignpostMetric.navigationTransitionMetric, XCTClockMetric(),
                                        Self.signpost("Week view load"), Self.signpost("Day detail load"),
                                        Self.signpost("Week load")]
        measure(metrics: metrics, options: options(manual: true)) {
            startMeasuring()
            weekButton.tap()
            let todayRow = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Today,'")).firstMatch
            XCTAssertTrue(todayRow.waitForExistence(timeout: 10))
            todayRow.tap()
            XCTAssertTrue(app.navigationBars["Today"].waitForExistence(timeout: 10))
            stopMeasuring()
            // Back to Today for the next iteration.
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.navigationBars.buttons.element(boundBy: 0).tap()
            XCTAssertTrue(weekButton.waitForExistence(timeout: 10))
        }
    }

    // MARK: Scrolling

    /// Scrolling the Week screen (hitch metrics need a device; the simulator may report only some).
    func testScrollWeek() {
        let app = makeApp()
        app.launch()
        XCTAssertTrue(app.buttons["Week"].waitForExistence(timeout: 10))
        app.buttons["Week"].tap()
        let scrollView = app.scrollViews.firstMatch
        XCTAssertTrue(scrollView.waitForExistence(timeout: 10))
        measure(metrics: [XCTOSSignpostMetric.scrollingAndDecelerationMetric], options: options(manual: true)) {
            startMeasuring()
            scrollView.swipeUp(velocity: .fast)
            stopMeasuring()
            scrollView.swipeDown(velocity: .fast)
        }
    }
}
