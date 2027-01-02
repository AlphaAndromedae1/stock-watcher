import WidgetKit
import SwiftUI
import UIKit

struct StockWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StockEntry

    var body: some View {
        content
            .padding(contentPadding)
            .containerBackground(for: .widget) { backgroundStyle }
    }

    /// Extra breathing room from the card edge (TradingView-style). The lock-
    /// screen accessory stays flush since its space is tight.
    private var contentPadding: EdgeInsets {
        family == .accessoryRectangular
            ? EdgeInsets()
            : EdgeInsets(top: 3, leading: 5, bottom: 3, trailing: 5)
    }

    @ViewBuilder
    private var backgroundStyle: some View {
        if family == .accessoryRectangular {
            Color.clear
        } else {
            Color(.secondarySystemGroupedBackground)
        }
    }

    @ViewBuilder
    private var content: some View {
        if entry.rows.isEmpty {
            emptyView
        } else {
            switch family {
            case .systemSmall: smallView
            case .accessoryRectangular: accessoryView
            default: listView
            }
        }
    }

    // MARK: Empty

    private var emptyView: some View {
        VStack(spacing: 4) {
            Image(systemName: "star")
            Text("Add stocks in\nStock Watcher")
                .font(.caption2)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.soft)
    }

    // MARK: Small (top 2)

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 2)
            ForEach(entry.rows.prefix(2)) { row in
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(row.symbol).font(.footnote.bold())
                        Spacer(minLength: 2)
                        ScoreLabel(score: row.score, band: row.band, isTechnicalOnly: row.isTechnicalOnly)
                    }
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.hasData ? Fmt.number(row.price) : "—")
                            .font(.title3.monospacedDigit().weight(.semibold))
                        Spacer(minLength: 2)
                        changeBadge(row)
                    }
                    if row.hasData && row.spark.values.count > 1 {
                        MiniSparkline(line: row.spark, up: row.isUp)
                            .frame(height: 15)
                    }
                }
                if row.id != entry.rows.prefix(2).last?.id {
                    Spacer(minLength: 7)
                }
            }
            Spacer(minLength: 0)
        }
        .widgetURL(entry.rows.first.flatMap { StockWatcherURL.stock($0.fullSymbol) })
    }

    // MARK: Medium / Large list

    private var listView: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.bottom, 6)
            ForEach(Array(entry.rows.enumerated()), id: \.element.id) { index, row in
                if let url = StockWatcherURL.stock(row.fullSymbol) {
                    Link(destination: url) { rowView(row) }
                } else {
                    rowView(row)
                }
                if index < entry.rows.count - 1 {
                    Divider().opacity(0.22).padding(.vertical, 7)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func rowView(_ row: WidgetRow) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(row.symbol)
                    .font(.subheadline.bold())
                Text(row.name)
                    .font(.caption2)
                    .foregroundStyle(.soft)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if row.hasData && row.spark.values.count > 1 {
                MiniSparkline(line: row.spark, up: row.isUp)
                    .frame(width: 40, height: 24)
            }
            ScoreLabel(score: row.score, band: row.band, isTechnicalOnly: row.isTechnicalOnly)
                .frame(minWidth: 66, alignment: .leading)
            VStack(alignment: .trailing, spacing: 1) {
                Text(row.hasData ? Fmt.number(row.price) : "—")
                    .font(.headline.monospacedDigit())
                changeBadge(row)
            }
            .frame(minWidth: 62, alignment: .trailing)
            .layoutPriority(1)
        }
    }

    // MARK: Lock-screen accessory

    private var accessoryView: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(entry.rows.prefix(2)) { row in
                HStack {
                    Text(row.symbol).font(.caption2.bold())
                    Spacer()
                    Text(row.hasData ? Fmt.number(row.price) : "—").font(.caption2.monospacedDigit())
                    Text(row.hasData ? Fmt.signedPercent(row.changePercent) : "")
                        .font(.caption2.monospacedDigit())
                }
            }
        }
        .widgetAccentable()
    }

    // MARK: Pieces

    private var header: some View {
        let isOpen = MarketHours.isTSXOpen(at: entry.date)
        return HStack(spacing: 6) {
            Text(isOpen ? "TSX · Open" : "TSX · Closed")
                .font(.caption2.bold()).foregroundStyle(.soft)
            Spacer(minLength: 4)
            if let mood = entry.mood, mood.headline != nil {
                moodPill(mood)
            } else {
                Text(Fmt.time(entry.date)).font(.caption2).foregroundStyle(.soft)
            }
        }
    }

    @ViewBuilder
    private func moodPill(_ mood: MarketMood) -> some View {
        if let value = mood.headline, let band = mood.band {
            HStack(spacing: 4) {
                let vix = "VIX \(Fmt.number(value, decimals: value >= 30 ? 0 : 1))"
                if family == .systemSmall {
                    Text(vix)
                } else {
                    Circle().fill(band.mark).frame(width: 7, height: 7)
                    Text("\(band.label) · \(vix)\(mood.vixCloseLabel.map { " · \($0)" } ?? "")")
                }
            }
            .font(.caption2.weight(.semibold).monospacedDigit())
            .foregroundStyle(.soft)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .accessibilityLabel("Market mood \(band.label), VIX \(Int(value))")
        }
    }

    private func changeBadge(_ row: WidgetRow) -> some View {
        Group {
            if row.hasData {
                ChangeText(text: Fmt.signedPercent(row.changePercent), up: row.isUp)
                    .font(.caption2.bold())
            } else {
                Text("—").font(.caption2).foregroundStyle(.soft)
            }
        }
    }
}
