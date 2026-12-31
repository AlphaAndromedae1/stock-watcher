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

        // The top of the detail screen: the score and technical rating before any scrolling.
        XCTAssertTrue(app.staticTexts["Technical Rating"].waitForExistence(timeout: 60), "The technical rating did not load")
        attach(app, name: "02a-stock-detail-top")

        // The collapsed reference groups, below the chart.
        let groups = app.staticTexts["Business quality"]
        if groups.waitForExistence(timeout: 10) {
            scroll(to: groups, in: app)
            attach(app, name: "02b-stock-detail-groups")
        }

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

    /// The Ideas tab in dark mode with the cards iOS 17 to 25 gets. The tab bar still looks like the simulator's iOS.
    func testIdeasWithClassicCards() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestSampleData", "-UITestClassicCards"]
        app.launch()
        app.tabBars.buttons["Ideas"].tap()
        XCTAssertTrue(app.staticTexts["Recommended Buys"].waitForExistence(timeout: 60), "Recommended Buys did not load")
        attach(app, name: "05-ideas-classic-dark")
        app.swipeUp()
        attach(app, name: "06-ideas-classic-dark-scrolled")
    }

    /// With no market data, Ideas says so instead of claiming nothing is rated a buy.
    func testIdeasWithNoDataSaysItCouldNotLoad() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestSampleData", "-UITestNoData"]
        app.launch()
        app.tabBars.buttons["Ideas"].tap()
        let note = app.staticTexts["Couldn't load the ratings. Check your connection, then pull to refresh."]
        XCTAssertTrue(note.waitForExistence(timeout: 60), "The failed load was not reported")
        XCTAssertFalse(app.staticTexts["No buy-rated TSX names right now."].exists)
        attach(app, name: "07-ideas-no-data")
    }

    /// Scrolls up until the element can be tapped or read, with a limit so a missing element fails rather than hangs.
    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        // Small, slow swipes in either direction, until the title sits near the top of the screen. The chart and its
        // key are then below it in the screenshot. Large swipes overshot the card and never came back to it.
        var lastTop: CGFloat?
        for _ in 0..<60 {
            guard element.exists else {
                app.swipeUp(velocity: .slow)
                continue
            }
            let top = element.frame.minY
            // The screen is already at its end, so another swipe can't move the title. Stop rather than swipe 60 times.
            if let lastTop, abs(top - lastTop) < 1 { return }
            lastTop = top
            if top > 330 {
                app.swipeUp(velocity: .slow)
            } else if top < 150 {
                app.swipeDown(velocity: .slow)
            } else {
                return
            }
        }
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
