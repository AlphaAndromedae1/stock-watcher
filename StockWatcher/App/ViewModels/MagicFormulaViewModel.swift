import Foundation
import Combine

/// Shows the Magic Formula ranking and runs it on request. Results are cached for a
/// day. A run starts when the user asks for one, and once a month for the track record.
@MainActor
final class MagicFormulaViewModel: ObservableObject {
    /// One for the whole app, so the monthly run and the card can't both run it.
    static let shared = MagicFormulaViewModel()

    @Published private(set) var ranking: MagicRanking?
    @Published private(set) var isRunning = false
    @Published private(set) var progress: Double = 0

    func onAppear() {
        if ranking == nil {
            ranking = MagicFormulaRunner.cachedRanking()
        }
    }

    /// `refresh` ignores cached prices, as "Run again" does.
    func run(refresh: Bool = false) async {
        guard !isRunning else { return }
        isRunning = true
        progress = 0
        defer { isRunning = false }

        let result = await MagicFormulaRunner.run(progress: { [weak self] fraction in
            Task { @MainActor in
                self?.progress = fraction
            }
        }, refresh: refresh)
        ranking = result
    }
}
