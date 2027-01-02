import SwiftUI

/// The track record of saved rankings. Each month's cohort is measured forward on request.
/// Tracking is informational only and never part of the Stock Watcher Score.
struct TrackingCard: View {
    @ObservedObject var model: TrackingViewModel

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Ranking track record", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.headline)
                Text("The first time you open the app each month, the three rankings run by themselves, and each is saved and followed forward. Keep the app open until they finish. A run that couldn't load enough stocks isn't saved, and is tried again later. The 12-month result is the headline. The 3- and 6-month results are early and mostly noise. Results compare the strongest third with the weakest third, and with the average of every name in that ranking. They're also compared with XIC.TO, a fund that holds the whole TSX index. Beating the other names doesn't help if that fund did better. Dividends count on both sides, and trading costs aren't taken off. Saved on this phone only, so deleting the app erases it. Settings › Backup saves a copy.")
                    .font(.caption).foregroundStyle(.soft)

                if model.cohorts.isEmpty {
                    Text("No rankings saved yet.")
                        .font(.caption).foregroundStyle(.soft)
                } else {
                    ForEach(model.cohorts) { cohort in
                        cohortRow(cohort)
                    }
                }
            }
        }
    }

    private func cohortRow(_ cohort: RankingSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(cohort.source))
                        .font(.subheadline.weight(.medium))
                    Text("\(cohort.month) · \(cohort.names.count) names")
                        .font(.caption).foregroundStyle(.soft)
                }
                Spacer()
                Button(model.reports[cohort.id] == nil ? "Measure" : "Measure again") {
                    Task { await model.measure(cohort) }
                }
                .font(.subheadline)
                .disabled(model.measuring != nil)
            }
            if model.measuring == cohort.id {
                ProgressView().controlSize(.small)
            }
            if let report = model.reports[cohort.id] {
                reportView(report)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func reportView(_ report: CohortReport) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if report.results.isEmpty {
                Text("No horizon has completed yet. The first result appears three months after the ranking. Prices run through \(report.lastComplete).")
                    .font(.caption).foregroundStyle(.soft)
            }
            ForEach(report.results, id: \.horizonMonths) { result in
                VStack(alignment: .leading, spacing: 2) {
                    Text(horizonTitle(result.horizonMonths))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(result.horizonMonths == 12 ? Color.primary : Tone.soft)
                    Text("Strongest third vs weakest: \(signed(result.topMinusBottom))")
                        .font(.caption.monospacedDigit())
                    Text("Strongest third vs every name: \(signed(result.topMinusUniverse))")
                        .font(.caption.monospacedDigit())
                    if let gap = result.topMinusBenchmark, let fund = result.benchmarkReturn {
                        Text("Strongest third vs TSX index fund: \(signed(gap))")
                            .font(.caption.monospacedDigit())
                        Text("Strongest third \(signed(result.topThirdReturn)), XIC.TO \(signed(fund)), dividends included")
                            .font(.caption2.monospacedDigit()).foregroundStyle(.soft)
                    } else {
                        Text("The TSX index fund's prices didn't load. Measure again to compare with it.")
                            .font(.caption2).foregroundStyle(.soft)
                    }
                    Text("\(result.namesMeasured) measured, \(result.namesDropped) with no price now. Prices through \(report.lastComplete).")
                        .font(.caption2).foregroundStyle(.soft)
                }
            }
        }
    }

    private func title(_ source: String) -> String {
        switch source {
        case "overall": return "Overall ranking"
        case "magic": return "Magic Formula"
        default: return "Factor ranking"
        }
    }

    private func horizonTitle(_ months: Int) -> String {
        months == 12 ? "12 months (headline)" : "\(months) months (early, mostly noise)"
    }

    private func signed(_ fraction: Double) -> String {
        String(format: "%+.1f%%", fraction * 100)
    }
}
