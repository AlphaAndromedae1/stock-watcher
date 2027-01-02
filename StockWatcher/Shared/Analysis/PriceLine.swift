import Foundation

/// The small price line beside a stock's daily change. It starts at the previous close, like the change itself, so a
/// line that ends higher always sits beside a gain.
public struct PriceLine: Hashable, Sendable {
    public var values: [Double]
    /// False when only daily bars loaded. The line then covers weeks, so it isn't coloured by the day's change.
    public var coversDay: Bool

    public init(values: [Double], coversDay: Bool) {
        self.values = values
        self.coversDay = coversDay
    }

    /// The latest day's bars out of `candles`, or the last 48 bars when those are daily.
    public init(candles: [Candle], quote: Quote) {
        let bars = candles.filter { $0.close.isFinite }
        let start = bars.last.map { Calendar.current.startOfDay(for: $0.date) } ?? .distantPast
        let day = bars.filter { $0.date >= start }
        // A single bar on the last day is a daily one, unless it's all there is: the first minutes of trading.
        if day.count > 1 || bars.count == 1 {
            // Gold trades nearly all day, and its 270 or so bars would smear into a blot at this size.
            let step = max(1, day.count / 48)
            let closes = stride(from: 0, to: day.count, by: step).map { day[$0].close }
            self.init(values: [quote.previousClose] + closes + [quote.price], coversDay: true)
        } else {
            self.init(values: bars.suffix(48).map(\.close), coversDay: false)
        }
    }
}
