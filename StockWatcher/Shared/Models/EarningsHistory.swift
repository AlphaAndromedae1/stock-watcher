import Foundation

/// Recent quarterly earnings — revenue, net income, and EPS actual vs. estimate.
/// Best-effort from Yahoo's `earnings` module; every field optional.
/// Quarters are ordered oldest → newest.
public struct EarningsHistory: Equatable, Sendable, Codable {
    public struct Quarter: Equatable, Sendable, Codable, Identifiable {
        public let label: String        // "1Q2024"
        public let revenue: Double?
        public let earnings: Double?     // net income
        public let epsActual: Double?
        public let epsEstimate: Double?
        public let reportedDate: Date?
        public var id: String { label }

        public init(label: String, revenue: Double?, earnings: Double?,
                    epsActual: Double?, epsEstimate: Double?, reportedDate: Date? = nil) {
            self.label = label
            self.revenue = revenue
            self.earnings = earnings
            self.epsActual = epsActual
            self.epsEstimate = epsEstimate
            self.reportedDate = reportedDate
        }

        /// Did reported EPS meet or beat the estimate? nil if either is missing.
        public var beatEstimate: Bool? {
            guard let a = epsActual, let e = epsEstimate else { return nil }
            return a >= e
        }

        /// How far reported EPS landed from the estimate, e.g. "Beat by 4.3%". A percentage of a loss or of an estimate
        /// near zero is meaningless, so those give the difference per share. Nil if either figure is missing.
        public var surpriseText: String? {
            guard let a = epsActual, let e = epsEstimate else { return nil }
            let gap = abs(a - e)
            let size = e >= 0.05 ? Fmt.percentFromFraction(gap / e) : "\(Fmt.number(gap)) a share"
            if size == "0.0%" || size == "0.00 a share" { return "Matched the estimate" }
            return "\(a > e ? "Beat" : "Missed") by \(size)"
        }
    }

    public var quarters: [Quarter]

    public init() { quarters = [] }

    public var isEmpty: Bool { quarters.isEmpty }
}
