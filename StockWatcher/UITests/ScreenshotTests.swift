import XCTest

/// Opens the main screens with sample market data, so the layout is checked in a real simulator and the screenshots are
/// the same on every run. Each screenshot is attached to the test result, and CI uploads them as an artifact.
final class ScreenshotTests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    func testMainScreens() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestSampleData"]
        app.launch()

        // Watchlist.
        XCTAssertTrue(app.navigationBars["TSX Watchlist"].waitForExistence(timeout: 30), "The watchlist did not appear")
        attach(app, name: "01-watchlist")

        // Stock detail for RY, scrolled to the Possible Outcomes card.
        app.staticTexts["RY"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["RY"].waitForExistence(timeout: 30), "The RY detail screen did not open")
        let outcomes = app.staticTexts["Possible Outcomes"]
        XCTAssertTrue(outcomes.waitForExistence(timeout: 60), "The outcomes card did not load")
        scroll(to: outcomes, in: app)
        attach(app, name: "02-stock-detail-outcomes")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Portfolio, from the link at the top of the watchlist.
        app.staticTexts["Risk, dividends, tax checks and trade log"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Portfolio"].waitForExistence(timeout: 30), "The portfolio did not open")
        attach(app, name: "03-portfolio")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Ideas tab.
        app.tabBars.buttons["Ideas"].tap()
        XCTAssertTrue(app.staticTexts["Recommended Buys"].waitForExistence(timeout: 60), "Recommended Buys did not load")
        attach(app, name: "04-ideas")
    }

    /// Scrolls up until the element can be tapped or read, with a limit so a missing element fails rather than hangs.
    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        // Scroll until the title sits near the top of the screen, so the chart and its key are below it in the shot.
        var swipes = 0
        while swipes < 16 && !(element.exists && element.frame.minY > 150 && element.frame.minY < 330) {
            app.swipeUp()
            swipes += 1
        }
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
