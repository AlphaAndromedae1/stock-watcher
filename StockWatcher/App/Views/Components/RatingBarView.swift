import SwiftUI

/// The rating's name, and where it sits on the five steps from Strong downtrend to Strong uptrend.
struct RatingBarView: View {
    let recommendation: Recommendation
    private static let steps: [Recommendation] = [.strongSell, .sell, .neutral, .buy, .strongBuy]

    private var icon: String {
        switch recommendation {
        case .strongBuy, .buy:   return "arrowtriangle.up.fill"
        case .neutral:           return "minus"
        case .sell, .strongSell: return "arrowtriangle.down.fill"
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Technical Rating").font(.headline)
                Spacer()
                Label(recommendation.trendLabel, systemImage: icon)
                    .imageScale(.small)
                    .font(.headline)
                    .foregroundStyle(recommendation.color)
            }
            HStack(spacing: 3) {
                ForEach(Self.steps, id: \.self) { step in
                    Capsule().fill(step == recommendation ? step.mark : Tone.track).frame(height: 9)
                }
            }
            .accessibilityHidden(true)
            HStack {
                Text(Recommendation.strongSell.trendLabel)
                Spacer()
                Text(Recommendation.strongBuy.trendLabel)
            }
            .font(.caption).foregroundStyle(.soft)
            .accessibilityHidden(true)
        }
    }
}
