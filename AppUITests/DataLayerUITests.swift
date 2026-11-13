import XCTest

/// M2 definition of done: a manual entry added through the UI survives terminating and relaunching the app.
final class DataLayerUITests: XCTestCase {
    private let typedEntry = NSPredicate(format: "label CONTAINS %@", "· Entered by you")

    @MainActor
    private func openDataScreen(_ app: XCUIApplication) {
        app.tabBars.buttons["Sleep"].tap()
        app.navigationBars.buttons["Sleep data"].tap()
        XCTAssertTrue(app.navigationBars["Sleep data"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testManualEntryPersistsAcrossRelaunch() {
        let app = XCUIApplication()
        app.launch()
        openDataScreen(app)
        let before = app.buttons.matching(typedEntry).count

        app.navigationBars.buttons["Add"].tap()
        app.navigationBars["Add sleep"].buttons["Save"].tap()
        let added = expectation(for: NSPredicate(format: "count == %d", before + 1),
                                evaluatedWith: app.buttons.matching(typedEntry))
        wait(for: [added], timeout: 5)
        keepScreenshot(app, named: "after-add")

        app.terminate()
        app.launch()
        openDataScreen(app)
        let persisted = expectation(for: NSPredicate(format: "count == %d", before + 1),
                                    evaluatedWith: app.buttons.matching(typedEntry))
        wait(for: [persisted], timeout: 5)
        keepScreenshot(app, named: "after-relaunch")
    }

    /// Screenshots of the data screen on each invented history, for checking the layout by eye.
    @MainActor
    func testFixtureScreens() {
        for fixture in ["irregular", "empty"] {
            let app = XCUIApplication()
            app.launchArguments = ["-fixture", fixture]
            app.launch()
            openDataScreen(app)
            keepScreenshot(app, named: "\(fixture)-top")
            app.swipeUp()
            app.swipeUp()
            keepScreenshot(app, named: "\(fixture)-days")
            app.terminate()
        }
    }

    @MainActor
    private func keepScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
