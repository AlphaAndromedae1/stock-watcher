import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// Holdings are keyed by symbol and account, so one stock can be held in more than one account. The combined view
/// adds the accounts together, and older holdings without an account still load.
final class HoldingsTests: XCTestCase {

    private func store() -> HoldingsStore {
        let suite = UserDefaults(suiteName: "holdings-tests-\(UUID().uuidString)") ?? .standard
        return HoldingsStore(defaults: suite)
    }

    func testSameStockInTwoAccountsIsTwoRows() {
        let store = store()
        store.save(Holding(symbol: "RY.TO", shares: 10, costBasis: 100, account: .tfsa))
        store.save(Holding(symbol: "RY.TO", shares: 30, costBasis: 120, account: .nonRegistered))

        XCTAssertEqual(store.holdings(symbol: "RY.TO").count, 2)
        XCTAssertEqual(Set(store.holdings(symbol: "RY.TO").map { $0.id }).count, 2)
    }

    /// Saving again in the same account replaces that row rather than adding a third.
    func testSavingTheSameAccountReplacesItsRow() {
        let store = store()
        store.save(Holding(symbol: "RY.TO", shares: 10, costBasis: 100, account: .tfsa))
        store.save(Holding(symbol: "RY.TO", shares: 15, costBasis: 101, account: .tfsa))

        let rows = store.holdings(symbol: "RY.TO")
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.shares ?? .nan, 15, accuracy: 1e-9)
    }

    /// Removing one account leaves the other account's row untouched.
    func testRemovingOneAccountKeepsTheOther() {
        let store = store()
        store.save(Holding(symbol: "RY.TO", shares: 10, costBasis: 100, account: .tfsa))
        store.save(Holding(symbol: "RY.TO", shares: 30, costBasis: 120, account: .nonRegistered))

        store.remove(symbol: "RY.TO", account: .tfsa)

        let rows = store.holdings(symbol: "RY.TO")
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows.first?.account, .nonRegistered)
    }

    /// Ten shares at 20 in the TFSA (cost 200), and thirty at 40 in a non-registered account (cost 1,200).
    /// Together that's forty shares and 1,400 of cost, an average of 35.
    func testCombinedViewAddsTheAccountsWithAWeightedAverage() {
        let combined = HoldingsStore.combined([
            Holding(symbol: "RY.TO", shares: 10, costBasis: 20, account: .tfsa),
            Holding(symbol: "RY.TO", shares: 30, costBasis: 40, account: .nonRegistered),
            Holding(symbol: "BCE.TO", shares: 5, costBasis: 50)
        ])

        XCTAssertEqual(combined["RY.TO"]?.shares ?? .nan, 40, accuracy: 1e-9)
        XCTAssertEqual(combined["RY.TO"]?.costBasis ?? .nan, 35, accuracy: 1e-9)
        XCTAssertEqual(combined["BCE.TO"]?.shares ?? .nan, 5, accuracy: 1e-9)
    }

    /// A row with no shares is removed when saved, so an empty position doesn't linger in one account.
    func testZeroSharesRemovesTheRow() {
        let store = store()
        store.save(Holding(symbol: "RY.TO", shares: 10, costBasis: 100, account: .tfsa))
        store.save(Holding(symbol: "RY.TO", shares: 0, costBasis: 100, account: .tfsa))
        XCTAssertTrue(store.holdings(symbol: "RY.TO").isEmpty)
    }

    /// Holdings saved before accounts existed have no account key. They still load, with the account not set.
    func testOlderHoldingsWithoutAnAccountStillDecode() throws {
        let json = #"{"symbol":"RY.TO","shares":10,"costBasis":100}"#
        let holding = try JSONDecoder().decode(Holding.self, from: Data(json.utf8))
        XCTAssertNil(holding.account)
        XCTAssertEqual(holding.id, "RY.TO|unset")
    }
}
