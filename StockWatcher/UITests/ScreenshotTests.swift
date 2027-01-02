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

        // Stock detail for RY, from the top down to the reference groups.
        app.staticTexts["RY"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["RY"].waitForExistence(timeout: 30), "The RY detail screen did not open")

        // The top of the detail screen: Possible Outcomes comes first.
        XCTAssertTrue(app.staticTexts["Possible Outcomes"].waitForExistence(timeout: 60), "The outcomes card did not load")
        let rating = app.staticTexts["Technical Rating"]
        XCTAssertTrue(rating.waitForExistence(timeout: 60), "The technical rating did not load")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Ends 10%+ lower'")).firstMatch.waitForExistence(timeout: 30), "The simulated range did not load")
        attach(app, name: "02a-stock-detail-top")

        scroll(to: rating, in: app)
        attach(app, name: "02-stock-detail-rating")

        // The collapsed reference groups, below the chart.
        let groups = app.staticTexts["Business quality"]
        if groups.waitForExistence(timeout: 10) {
            scroll(to: groups, in: app)
            attach(app, name: "02b-stock-detail-groups")
        }

        app.navigationBars.buttons.element(boundBy: 0).tap()

        // Portfolio, from the link at the top of the watchlist.
        app.staticTexts["Risk, dividends, tax checks and trade log"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Portfolio"].waitForExistence(timeout: 30), "The portfolio did not open")
        attach(app, name: "03-portfolio")

        // The form for a U.S. purchase, which asks for the settlement date's rate.
        app.navigationBars["Portfolio"].buttons["Add"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Listing currency'")).firstMatch.tap()
        app.buttons["USD"].firstMatch.tap()
        XCTAssertTrue(app.textFields["CAD per USD on the settlement date"].waitForExistence(timeout: 10), "The rate field did not show")
        attach(app, name: "03e-add-usd")
        app.buttons["Cancel"].tap()

        // The form for a split, then the tax checks and the screen they link to.
        app.navigationBars["Portfolio"].buttons["Add"].tap()
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Type'")).firstMatch.tap()
        app.buttons["Split"].firstMatch.tap()
        XCTAssertTrue(app.textFields["New shares for each old one"].waitForExistence(timeout: 10), "The split form did not open")
        attach(app, name: "03a-add-split")
        app.buttons["Cancel"].tap()
        let back = app.navigationBars.buttons.element(boundBy: 0)
        let taxChecks = app.staticTexts["Tax checks"]
        scroll(to: taxChecks, in: app)
        attach(app, name: "03f-portfolio-rows")
        taxChecks.tap()
        XCTAssertTrue(app.navigationBars["Tax checks"].waitForExistence(timeout: 10), "The tax checks did not open")
        attach(app, name: "03b-tax-checks")
        let listings = app.staticTexts["Tickers and residency"]
        scroll(to: listings, in: app)
        listings.tap()
        XCTAssertTrue(app.navigationBars["Tickers and residency"].waitForExistence(timeout: 10), "The tickers screen did not open")
        attach(app, name: "03c-tickers-residency")
        back.tap()
        XCTAssertTrue(app.navigationBars["Tax checks"].waitForExistence(timeout: 10))
        back.tap()
        for (row, name) in [("Trade log", "03d-trade-log"), ("Holdings vs log", "03g-holdings-vs-log"),
                            ("Account placement", "03h-placement"), ("Trading pattern", "03i-pattern")] {
            XCTAssertTrue(app.navigationBars["Portfolio"].waitForExistence(timeout: 10))
            // These two rows show only when there's something on their page. The sample trades turn a year old in 2027.
            if ["Account placement", "Trading pattern"].contains(row), !app.staticTexts[row].exists { continue }
            scroll(to: app.staticTexts[row], in: app)
            app.staticTexts[row].tap()
            XCTAssertTrue(app.navigationBars[row].waitForExistence(timeout: 10), "\(row) did not open")
            attach(app, name: name)
            back.tap()
        }
        XCTAssertTrue(app.navigationBars["Portfolio"].waitForExistence(timeout: 10))
        back.tap()

        // Ideas tab.
        app.tabBars.buttons["Ideas"].tap()
        XCTAssertTrue(app.staticTexts["Strongest trends"].waitForExistence(timeout: 60), "Strongest trends did not load")
        attach(app, name: "04-ideas")
    }

    /// The Ideas tab in dark mode with the cards iOS 17 to 25 gets. The tab bar still looks like the simulator's iOS.
    func testIdeasWithClassicCards() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestSampleData", "-UITestClassicCards"]
        app.launch()
        app.tabBars.buttons["Ideas"].tap()
        XCTAssertTrue(app.staticTexts["Strongest trends"].waitForExistence(timeout: 60), "Strongest trends did not load")
        attach(app, name: "05-ideas-classic-dark")
        app.swipeUp()
        attach(app, name: "06-ideas-classic-dark-scrolled")
    }

    /// The main screens with the cards iOS 17 to 25 gets, in dark mode and then in light.
    func testScreensWithClassicCards() {
        for look in ["dark", "light"] {
            let app = XCUIApplication()
            app.launchArguments = ["-UITestSampleData", "-UITestClassicCards"] + (look == "light" ? ["-UITestLight"] : [])
            app.launch()
            XCTAssertTrue(app.staticTexts["Risk, dividends, tax checks and trade log"].waitForExistence(timeout: 30))
            // The portfolio figure shows that the prices have loaded.
            _ = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Portfolio ·'")).firstMatch.waitForExistence(timeout: 30)
            attach(app, name: "08-\(look)-watchlist")
            app.staticTexts["RY"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Technical Rating"].waitForExistence(timeout: 60), "The technical rating did not load")
            attach(app, name: "09-\(look)-detail")
            scroll(to: app.staticTexts["Price"], in: app)
            attach(app, name: "10-\(look)-detail-price")
            // The groups that open inside their own box: one with a single card, and one with several.
            for (title, name) in [("Chart Signals", "10a"), ("Business quality", "10b")] {
                scroll(to: app.staticTexts[title], in: app)
                app.staticTexts[title].tap()
                attach(app, name: "\(name)-\(look)-open-group")
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            // The one sample stock with company figures.
            app.staticTexts["CNQ"].firstMatch.tap()
            let changes = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'The direction'")).firstMatch
            XCTAssertTrue(changes.waitForExistence(timeout: 60), "How often the trend changed did not show")
            scroll(to: app.staticTexts["Technical Rating"], in: app)
            attach(app, name: "10c-\(look)-trend-changes")
            for (group, title, name) in [("Business quality", "Fundamentals", "10d"), ("Price and outlook", "Earnings Trend", "10e")] {
                scroll(to: app.staticTexts[group], in: app)
                app.staticTexts[group].tap()
                scroll(to: app.staticTexts[title], in: app)
                XCTAssertTrue(app.staticTexts[title].exists, "\(title) did not show")
                attach(app, name: "\(name)-\(look)-company")
            }
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.staticTexts["Risk, dividends, tax checks and trade log"].firstMatch.tap()
            XCTAssertTrue(app.staticTexts["Risk"].waitForExistence(timeout: 60), "The risk card did not load")
            attach(app, name: "11-\(look)-portfolio")
            scroll(to: app.staticTexts["Tax checks"], in: app)
            attach(app, name: "11a-\(look)-portfolio-rows")
            app.navigationBars.buttons.element(boundBy: 0).tap()
            app.tabBars.buttons["Ideas"].tap()
            XCTAssertTrue(app.staticTexts["Strongest trends"].waitForExistence(timeout: 60))
            attach(app, name: "12-\(look)-ideas")
            XCTAssertTrue(app.staticTexts["Left out by that limit: GWO."].exists, "The overall ranking did not show")
            app.swipeUp()
            attach(app, name: "12a-\(look)-overall")
            scroll(to: app.staticTexts["Left out by that limit: GWO."], in: app)
            attach(app, name: "12b-\(look)-overall-end")
            app.tabBars.buttons["Search"].tap()
            XCTAssertTrue(app.navigationBars["Search"].waitForExistence(timeout: 30))
            attach(app, name: "13-\(look)-search")
            app.tabBars.buttons["Settings"].tap()
            XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 30))
            attach(app, name: "14-\(look)-settings")
            scroll(to: app.staticTexts["Backup"], in: app)
            XCTAssertTrue(app.buttons["Save a backup"].exists, "The backup section did not show")
            attach(app, name: "15-\(look)-settings-backup")
            scroll(to: app.staticTexts["Updates"], in: app)
            XCTAssertTrue(app.buttons["Check for updates"].exists, "The update section did not show")
            attach(app, name: "16-\(look)-settings-updates")
            app.terminate()
        }
    }

    /// With no market data, Ideas says so instead of claiming nothing is in an uptrend.
    func testIdeasWithNoDataSaysItCouldNotLoad() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestSampleData", "-UITestNoData"]
        app.launch()
        app.tabBars.buttons["Ideas"].tap()
        let note = app.staticTexts["Couldn't load the ratings. Check your connection, then pull to refresh."]
        XCTAssertTrue(note.waitForExistence(timeout: 60), "The failed load was not reported")
        XCTAssertFalse(app.staticTexts["No TSX names in an uptrend right now."].exists)
        attach(app, name: "07-ideas-no-data")
    }

    /// Scrolls up until the element can be tapped or read, with a limit so a missing element fails rather than hangs.
    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        // Drags the title to near the top of the screen, so the chart and its key are below it in the screenshot. Each
        // drag covers only the distance that is left: swipes coasted past the title, back and forth, until the 40-minute
        // limit ended the run.
        var lastTop: CGFloat?
        for step in 0..<60 {
            guard element.exists else {
                // A list drops rows that are off screen, so a title can be passed without being seen. Each drag is a third
                // of the screen with no coasting, down the page and then back. It runs along the right margin, where a
                // slider or button can't take it.
                let down = (step / 15).isMultiple(of: 2)
                let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.7))
                let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.35))
                (down ? low : high).press(forDuration: 0.05, thenDragTo: down ? high : low, withVelocity: .default, thenHoldForDuration: 0.1)
                continue
            }
            let top = element.frame.minY
            // The screen is already at its end, so another swipe can't move the title. Stop rather than swipe 60 times.
            if let lastTop, abs(top - lastTop) < 1 { return }
            lastTop = top
            if (150...330).contains(top) { return }
            let move = max(-280, min(280, 240 - top))
            let middle = app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5))
            middle.withOffset(CGVector(dx: 0, dy: -move / 2))
                .press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: move / 2)), withVelocity: .default, thenHoldForDuration: 0.1)
        }
    }

    private func attach(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
