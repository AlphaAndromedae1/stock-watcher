import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Account placement notes, the registered-account trading pattern, and the held-name alert rules, with
/// hand-worked numbers.
final class AccountTrackingTests: XCTestCase {

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
            ?? Date(timeIntervalSince1970: 0)
    }

    /// A trade in AAA.TO unless a symbol is given.
    private func trade(_ day: Date, buy: Bool = true, shares: Double, price: Double = 10,
                       account: TaxAccount = .nonRegistered) -> TradeRecord {
        trade("AAA.TO", day, buy: buy, shares: shares, price: price, account: account)
    }

    private func trade(_ symbol: String, _ day: Date, buy: Bool = true, shares: Double, price: Double = 10,
                       account: TaxAccount = .nonRegistered) -> TradeRecord {
        TradeRecord(symbol: symbol, date: day, isBuy: buy, shares: shares, price: price, currency: "CAD",
                    fxToCAD: 1, feesCAD: 0, account: account, setup: nil)
    }

    // MARK: Placement

    /// XYZ is a U.S.-style listing paying 2.5% on 540 CAD. In a TFSA, 15% withholding is lost for good:
    /// 540 × 2.5% × 15% = 2.025, so about 2 CAD a year.
    func testTFSAUSDividendPayerIsFlaggedWithItsYearlyCost() {
        let hint = PlacementHints.hint(symbol: "XYZ", account: .tfsa, dividendYield: 0.025, marketValueCAD: 540)
        XCTAssertEqual(hint?.review, true)
        XCTAssertTrue(hint?.text.contains("About 2 CAD a year") ?? false, hint?.text ?? "")
    }

    /// Held directly in an RRSP, U.S. dividends are generally exempt, so there's nothing to fix.
    func testRRSPUSDividendPayerIsNotFlagged() {
        let hint = PlacementHints.hint(symbol: "XYZ", account: .rrsp, dividendYield: 0.025, marketValueCAD: 540)
        XCTAssertEqual(hint?.review, false)
    }

    /// In a non-registered account, the withholding is recoverable through the foreign tax credit.
    func testNonRegisteredUSDividendPayerIsNotFlagged() {
        let hint = PlacementHints.hint(symbol: "XYZ", account: .nonRegistered, dividendYield: 0.025, marketValueCAD: 540)
        XCTAssertEqual(hint?.review, false)
    }

    /// A Canadian listing has no U.S. withholding, so the account changes nothing and no hint is needed.
    func testCanadianListingGivesNoReviewFlag() {
        let hint = PlacementHints.hint(symbol: "RY.TO", account: .tfsa, dividendYield: 0.04, marketValueCAD: 5000)
        XCTAssertEqual(hint?.review, false)
    }

    /// With no account set, a prompt appears only for a U.S. payer, where the account matters.
    func testMissingAccountPromptsOnlyForUSPayers() {
        XCTAssertNotNil(PlacementHints.hint(symbol: "XYZ", account: nil, dividendYield: 0.025, marketValueCAD: 540))
        XCTAssertNil(PlacementHints.hint(symbol: "RY.TO", account: nil, dividendYield: 0.04, marketValueCAD: 5000))
    }

    // MARK: Trading pattern

    /// Bought 100 on 1 January. Sold 50 on 11 January (10 days) and 50 on 1 March (59 days). Average holding period
    /// is (50×10 + 50×59) ÷ 100 = 34.5 days. Half the sold shares were held under 30 days, which meets the flag.
    func testShortHoldsAreFlaggedInTheTFSA() {
        let trades = [
            trade(date(2026, 1, 1), shares: 100, account: .tfsa),
            trade(date(2026, 1, 11), buy: false, shares: 50, account: .tfsa),
            trade(date(2026, 3, 1), buy: false, shares: 50, account: .tfsa)
        ]
        let pattern = TradingPattern.summarize(trades: trades, now: date(2026, 6, 1)).first { $0.account == .tfsa }

        XCTAssertEqual(pattern?.trades, 3)
        XCTAssertEqual(pattern?.soldShares ?? .nan, 100, accuracy: 1e-9)
        XCTAssertEqual(pattern?.shareHeldUnder30Days ?? .nan, 0.5, accuracy: 1e-9)
        XCTAssertEqual(pattern?.averageDaysHeld ?? .nan, 34.5, accuracy: 1e-9)
        XCTAssertTrue(pattern?.flags.contains { $0.contains("half or more of sold shares") } ?? false)
        XCTAssertTrue(pattern?.flags.contains { $0.contains("The CRA sets no number") } ?? false)
        XCTAssertTrue(pattern?.flags.contains { $0.contains("S3-F10-C1") } ?? false)
    }

    /// Twenty-four buys in the last year is the frequency threshold, so the flag is raised.
    func testFrequentTradingIsFlagged() {
        let trades = (0..<24).map { index in
            trade(date(2026, 1, 1).addingTimeInterval(Double(index) * 86_400), shares: 1)
        }
        let pattern = TradingPattern.summarize(trades: trades, now: date(2026, 6, 1)).first { $0.account == .nonRegistered }
        XCTAssertEqual(pattern?.trades, 24)
        XCTAssertTrue(pattern?.flags.contains { $0.contains("24 or more trades") } ?? false)
    }

    /// A sale in the TFSA isn't matched with a purchase in a non-registered account. So the TFSA sold nothing it held.
    func testAccountsAreMatchedSeparately() {
        let trades = [
            trade(date(2026, 1, 1), shares: 100),
            trade(date(2026, 1, 5), buy: false, shares: 100, account: .tfsa)
        ]
        let tfsa = TradingPattern.summarize(trades: trades, now: date(2026, 6, 1)).first { $0.account == .tfsa }
        XCTAssertEqual(tfsa?.soldShares ?? .nan, 0, accuracy: 1e-9)
        XCTAssertNil(tfsa?.averageDaysHeld)
    }

    /// Trades from before the 12-month window don't count, so there's no pattern to show.
    func testTradesBeforeTheWindowAreIgnored() {
        let trades = [
            trade(date(2025, 1, 1), shares: 10),
            trade(date(2025, 2, 1), buy: false, shares: 10)
        ]
        XCTAssertTrue(TradingPattern.summarize(trades: trades, now: date(2026, 6, 1)).isEmpty)
    }

    // MARK: Held-name alerts

    private let now = Date(timeIntervalSince1970: 1_780_272_000)   // 1 June 2026, midnight UTC.

    /// The first look only sets the baseline, so an existing distress reading doesn't alert on install.
    func testFirstLookOnlySetsTheBaseline() {
        let result = HeldWatch.evaluate(symbol: "A.TO", previous: nil, altmanZone: .distress, inTopThird: false,
                                        nextEarnings: nil, now: now)
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertEqual(result.state.altmanZone, "distress")
    }

    func testMovingIntoDistressAlerts() {
        let previous = HeldState(altmanZone: "grey", inTopThird: nil, announcedEarningsDay: nil)
        let result = HeldWatch.evaluate(symbol: "A.TO", previous: previous, altmanZone: .distress, inTopThird: nil,
                                        nextEarnings: nil, now: now)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts.first?.text.contains("distress") ?? false)
    }

    func testStayingInDistressDoesNotRepeat() {
        let previous = HeldState(altmanZone: "distress", inTopThird: nil, announcedEarningsDay: nil)
        let result = HeldWatch.evaluate(symbol: "A.TO", previous: previous, altmanZone: .distress, inTopThird: nil,
                                        nextEarnings: nil, now: now)
        XCTAssertTrue(result.alerts.isEmpty)
    }

    func testDroppingOutOfTheTopThirdAlerts() {
        let previous = HeldState(altmanZone: nil, inTopThird: true, announcedEarningsDay: nil)
        let result = HeldWatch.evaluate(symbol: "A.TO", previous: previous, altmanZone: nil, inTopThird: false,
                                        nextEarnings: nil, now: now)
        XCTAssertEqual(result.alerts.count, 1)
        XCTAssertTrue(result.alerts.first?.text.contains("top third") ?? false)
    }

    /// Earnings are 4 days away, inside the 7-day window. The alert fires once, and the second check stays quiet.
    func testEarningsWithinAWeekAreAnnouncedOnce() {
        let earnings = now.addingTimeInterval(4 * 86_400)
        let first = HeldWatch.evaluate(symbol: "A.TO", previous: nil, altmanZone: nil, inTopThird: nil,
                                       nextEarnings: earnings, now: now)
        XCTAssertEqual(first.alerts.count, 1)

        let second = HeldWatch.evaluate(symbol: "A.TO", previous: first.state, altmanZone: nil, inTopThird: nil,
                                        nextEarnings: earnings, now: now.addingTimeInterval(86_400))
        XCTAssertTrue(second.alerts.isEmpty)
    }

    /// Earnings 10 days away are outside the window, so nothing is announced yet.
    func testEarningsOutsideTheWindowAreNotAnnounced() {
        let result = HeldWatch.evaluate(symbol: "A.TO", previous: nil, altmanZone: nil, inTopThird: nil,
                                        nextEarnings: now.addingTimeInterval(10 * 86_400), now: now)
        XCTAssertTrue(result.alerts.isEmpty)
    }

    /// A missing reading keeps the earlier one, so a data gap doesn't look like a change.
    func testMissingReadingKeepsTheEarlierState() {
        let previous = HeldState(altmanZone: "grey", inTopThird: true, announcedEarningsDay: nil)
        let result = HeldWatch.evaluate(symbol: "A.TO", previous: previous, altmanZone: nil, inTopThird: nil,
                                        nextEarnings: nil, now: now)
        XCTAssertTrue(result.alerts.isEmpty)
        XCTAssertEqual(result.state.altmanZone, "grey")
        XCTAssertEqual(result.state.inTopThird, true)
    }
}
