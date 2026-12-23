import Foundation
import XCTest
// Shared sources are compiled directly into this test target.

/// SEC EDGAR figures for US 10-K filers. The fixture is Apple's company facts, cut to five concepts from FY2024 to
/// FY2026, so the expected values are the filed figures.
final class SECEdgarTests: XCTestCase {

    private let appleFacts = Data(#"""
{"cik":320193,"entityName":"Apple Inc.","facts":{"us-gaap":{"Revenues":{"units":{"USD":[]}},"RevenueFromContractWithCustomerExcludingAssessedTax":{"units":{"USD":[{"start":"2023-10-01","end":"2024-09-28","val":391035000000,"form":"10-K","fy":2024,"fp":"FY","filed":"2024-11-01"},{"start":"2023-10-01","end":"2024-09-28","val":391035000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"start":"2023-10-01","end":"2024-09-28","val":391035000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"},{"start":"2024-09-29","end":"2024-12-28","val":124300000000,"form":"10-Q","fy":2025,"fp":"Q1","filed":"2025-01-31"},{"start":"2024-09-29","end":"2024-12-28","val":124300000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"start":"2024-09-29","end":"2025-03-29","val":219659000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"start":"2024-09-29","end":"2025-03-29","val":219659000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"start":"2024-12-29","end":"2025-03-29","val":95359000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"start":"2024-12-29","end":"2025-03-29","val":95359000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"start":"2024-09-29","end":"2025-06-28","val":313695000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"start":"2024-09-29","end":"2025-06-28","val":313695000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"start":"2025-03-30","end":"2025-06-28","val":94036000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"start":"2025-03-30","end":"2025-06-28","val":94036000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"start":"2024-09-29","end":"2025-09-27","val":416161000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"start":"2024-09-29","end":"2025-09-27","val":416161000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"},{"start":"2025-09-28","end":"2025-12-27","val":143756000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"start":"2025-09-28","end":"2026-03-28","val":254940000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"start":"2025-12-28","end":"2026-03-28","val":111184000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"start":"2025-09-28","end":"2026-06-27","val":364357000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"start":"2026-03-29","end":"2026-06-27","val":109417000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"start":"2025-09-28","end":"2026-09-26","val":478834000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"}]}},"NetIncomeLoss":{"units":{"USD":[{"start":"2023-10-01","end":"2024-09-28","val":93736000000,"form":"10-K","fy":2024,"fp":"FY","filed":"2024-11-01"},{"start":"2023-10-01","end":"2024-09-28","val":93736000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"start":"2023-10-01","end":"2024-09-28","val":93736000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"},{"start":"2024-09-29","end":"2024-12-28","val":36330000000,"form":"10-Q","fy":2025,"fp":"Q1","filed":"2025-01-31"},{"start":"2024-09-29","end":"2024-12-28","val":36330000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"start":"2024-09-29","end":"2025-03-29","val":61110000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"start":"2024-09-29","end":"2025-03-29","val":61110000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"start":"2024-12-29","end":"2025-03-29","val":24780000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"start":"2024-12-29","end":"2025-03-29","val":24780000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"start":"2024-09-29","end":"2025-06-28","val":84544000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"start":"2024-09-29","end":"2025-06-28","val":84544000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"start":"2025-03-30","end":"2025-06-28","val":23434000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"start":"2025-03-30","end":"2025-06-28","val":23434000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"start":"2024-09-29","end":"2025-09-27","val":112010000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"start":"2024-09-29","end":"2025-09-27","val":112010000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"},{"start":"2025-09-28","end":"2025-12-27","val":42097000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"start":"2025-09-28","end":"2026-03-28","val":71675000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"start":"2025-12-28","end":"2026-03-28","val":29578000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"start":"2025-09-28","end":"2026-06-27","val":101464000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"start":"2026-03-29","end":"2026-06-27","val":29789000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"start":"2025-09-28","end":"2026-09-26","val":132175000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"}]}},"Assets":{"units":{"USD":[{"end":"2024-09-28","val":364980000000,"form":"10-K","fy":2024,"fp":"FY","filed":"2024-11-01"},{"end":"2024-09-28","val":364980000000,"form":"10-Q","fy":2025,"fp":"Q1","filed":"2025-01-31"},{"end":"2024-09-28","val":364980000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"end":"2024-09-28","val":364980000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"end":"2024-09-28","val":364980000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"end":"2024-12-28","val":344085000000,"form":"10-Q","fy":2025,"fp":"Q1","filed":"2025-01-31"},{"end":"2025-03-29","val":331233000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"end":"2025-06-28","val":331495000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"end":"2025-09-27","val":359241000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"end":"2025-09-27","val":359241000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"end":"2025-09-27","val":359241000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2025-09-27","val":359241000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2025-09-27","val":359241000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"},{"end":"2025-12-27","val":379297000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"end":"2026-03-28","val":371082000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2026-06-27","val":383266000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2026-09-26","val":404548000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"}]}},"Liabilities":{"units":{"USD":[{"end":"2024-09-28","val":308030000000,"form":"10-K","fy":2024,"fp":"FY","filed":"2024-11-01"},{"end":"2024-09-28","val":308030000000,"form":"10-Q","fy":2025,"fp":"Q1","filed":"2025-01-31"},{"end":"2024-09-28","val":308030000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"end":"2024-09-28","val":308030000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"end":"2024-09-28","val":308030000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"end":"2024-12-28","val":277327000000,"form":"10-Q","fy":2025,"fp":"Q1","filed":"2025-01-31"},{"end":"2025-03-29","val":264437000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"end":"2025-06-28","val":265665000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"end":"2025-09-27","val":285508000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"end":"2025-09-27","val":285508000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"end":"2025-09-27","val":285508000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2025-09-27","val":285508000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2025-09-27","val":285508000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"},{"end":"2025-12-27","val":291107000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"end":"2026-03-28","val":264591000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2026-06-27","val":275746000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2026-09-26","val":292455000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"}]}},"StockholdersEquity":{"units":{"USD":[{"end":"2024-09-28","val":56950000000,"form":"10-K","fy":2024,"fp":"FY","filed":"2024-11-01"},{"end":"2024-09-28","val":56950000000,"form":"10-Q","fy":2025,"fp":"Q1","filed":"2025-01-31"},{"end":"2024-09-28","val":56950000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"end":"2024-09-28","val":56950000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"end":"2024-09-28","val":56950000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"end":"2024-09-28","val":56950000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"end":"2024-09-28","val":56950000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2024-09-28","val":56950000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2024-09-28","val":56950000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"},{"end":"2024-12-28","val":66758000000,"form":"10-Q","fy":2025,"fp":"Q1","filed":"2025-01-31"},{"end":"2024-12-28","val":66758000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"end":"2024-12-28","val":66758000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"end":"2024-12-28","val":66758000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2025-03-29","val":66796000000,"form":"10-Q","fy":2025,"fp":"Q2","filed":"2025-05-02"},{"end":"2025-03-29","val":66796000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"end":"2025-03-29","val":66796000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2025-03-29","val":66796000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2025-06-28","val":65830000000,"form":"10-Q","fy":2025,"fp":"Q3","filed":"2025-08-01"},{"end":"2025-06-28","val":65830000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2025-09-27","val":73733000000,"form":"10-K","fy":2025,"fp":"FY","filed":"2025-10-31"},{"end":"2025-09-27","val":73733000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"end":"2025-09-27","val":73733000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2025-09-27","val":73733000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2025-09-27","val":73733000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"},{"end":"2025-12-27","val":88190000000,"form":"10-Q","fy":2026,"fp":"Q1","filed":"2026-01-30"},{"end":"2025-12-27","val":88190000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2026-03-28","val":106491000000,"form":"10-Q","fy":2026,"fp":"Q2","filed":"2026-05-01"},{"end":"2026-03-28","val":106491000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2026-06-27","val":107520000000,"form":"10-Q","fy":2026,"fp":"Q3","filed":"2026-07-31"},{"end":"2026-09-26","val":112093000000,"form":"10-K","fy":2026,"fp":"FY","filed":"2026-11-03"}]}}}}}
"""#.utf8)

    func testTickerMapPadsTheCik() {
        let json = Data(#"{"0":{"cik_str":320193,"ticker":"AAPL","title":"Apple Inc."}}"#.utf8)
        XCTAssertEqual(SECEdgar.cikMap(json)?["AAPL"], "0000320193")
    }

    /// Quarters a 10-K lists are dropped, and each year-end is read once.
    func testAnnualFiguresFromRealFilings() {
        let series = SECEdgar.annualSeries(companyFacts: appleFacts)
        let revenue = series?["annualTotalRevenue"] ?? []
        XCTAssertEqual(revenue.map(\.asOfDate), ["2026-09-26", "2025-09-27", "2024-09-28"])
        XCTAssertEqual(revenue.first { $0.asOfDate == "2025-09-27" }?.value, 416_161_000_000)
        XCTAssertEqual(series?["annualNetIncome"]?.first { $0.asOfDate == "2025-09-27" }?.value, 112_010_000_000)
        XCTAssertEqual(revenue.first?.currency, "USD")
    }

    /// Assets equal liabilities plus equity at every year-end, which confirms the concepts that were mapped.
    func testBalanceSheetIdentityHoldsForEachYear() {
        let series = SECEdgar.annualSeries(companyFacts: appleFacts) ?? [:]
        let assets = Dictionary(uniqueKeysWithValues: (series["annualTotalAssets"] ?? []).map { ($0.asOfDate, $0.value) })
        let liabilities = Dictionary(uniqueKeysWithValues: (series["annualTotalLiabilitiesNetMinorityInterest"] ?? []).map { ($0.asOfDate, $0.value) })
        let equity = Dictionary(uniqueKeysWithValues: (series["annualStockholdersEquity"] ?? []).map { ($0.asOfDate, $0.value) })
        XCTAssertEqual(assets.count, 3)
        for (date, value) in assets {
            XCTAssertEqual(value, (liabilities[date] ?? .nan) + (equity[date] ?? .nan), accuracy: 0.5, date)
        }
    }

    /// Where two filings report one period, the later filing's value is used.
    func testLatestFilingWinsForARepeatedPeriod() {
        let json = Data(#"""
        {"facts":{"us-gaap":{"Assets":{"units":{"USD":[
          {"end":"2024-06-30","val":100,"form":"10-K","fp":"FY","filed":"2024-08-01"},
          {"end":"2024-06-30","val":120,"form":"10-K/A","fp":"FY","filed":"2025-01-15"},
          {"end":"2024-03-31","val":999,"form":"10-Q","fp":"Q3","filed":"2024-05-01"}
        ]}}}}}
        """#.utf8)
        let assets = SECEdgar.annualSeries(companyFacts: json)?["annualTotalAssets"]
        XCTAssertEqual(assets?.map(\.asOfDate), ["2024-06-30"])
        XCTAssertEqual(assets?.first?.value, 120)
    }

    func testDayCountIsExact() {
        XCTAssertEqual(SECEdgar.dayCount(from: "2024-09-29", to: "2024-12-28"), 90)
        XCTAssertEqual(SECEdgar.dayCount(from: "2024-09-29", to: "2025-09-27"), 363)
        XCTAssertNil(SECEdgar.dayCount(from: "not a date", to: "2025-09-27"))
    }

    /// Yahoo dates Apple's year-end three days after SEC does. The SEC figure moves onto Yahoo's date, so the year keeps
    /// one row, and a Yahoo-only field on that date is replaced rather than doubled.
    func testSECYearEndMovesOntoYahoosDate() {
        let yahoo: [String: [AnnualPoint]] = [
            "annualNetIncome": [AnnualPoint(asOfDate: "2025-09-30", value: 1), AnnualPoint(asOfDate: "2024-09-30", value: 2)],
            "annualTotalDebt": [AnnualPoint(asOfDate: "2025-09-30", value: 5)]
        ]
        let sec: [String: [AnnualPoint]] = ["annualNetIncome": [
            AnnualPoint(asOfDate: "2025-09-27", value: 10), AnnualPoint(asOfDate: "2024-09-28", value: 20)
        ]]
        let merged = SECEdgar.merge(yahoo: yahoo, sec: sec)
        XCTAssertEqual(merged["annualNetIncome"]?.map(\.asOfDate), ["2025-09-30", "2024-09-30"])
        XCTAssertEqual(merged["annualNetIncome"]?.map(\.value), [10, 20])
        XCTAssertEqual(merged["annualTotalDebt"]?.map(\.value), [5])
    }

    /// SEC wins for the year-ends it reports. A year only Yahoo reports stays, so a gap in SEC data keeps the history.
    func testMergeKeepsTheYearsSECDoesNotReport() {
        let yahoo: [String: [AnnualPoint]] = ["annualNetIncome": [
            AnnualPoint(asOfDate: "2025-09-27", value: 1), AnnualPoint(asOfDate: "2024-09-28", value: 2),
            AnnualPoint(asOfDate: "2023-09-30", value: 3)
        ]]
        let sec: [String: [AnnualPoint]] = ["annualNetIncome": [
            AnnualPoint(asOfDate: "2025-09-27", value: 10), AnnualPoint(asOfDate: "2024-09-28", value: 20)
        ]]
        let merged = SECEdgar.merge(yahoo: yahoo, sec: sec)["annualNetIncome"] ?? []
        XCTAssertEqual(merged.map(\.asOfDate), ["2025-09-27", "2024-09-28", "2023-09-30"])
        XCTAssertEqual(merged.map(\.value), [10, 20, 3])
    }
}
