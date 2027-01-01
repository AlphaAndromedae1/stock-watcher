import Foundation
import Combine

/// Shows the overall ranking and runs it on request.
@MainActor
final class OverallViewModel: ObservableObject {
    @Published private(set) var ranking: OverallRanking?
    @Published private(set) var isRunning = false
    @Published private(set) var progress: Double = 0

    func onAppear() {
        if ranking == nil { ranking = OverallRunner.cachedRanking() }
    }

    /// `refresh` ignores cached prices, as "Run again" does.
    func run(refresh: Bool = false) async {
        guard !isRunning else { return }
        isRunning = true
        progress = 0
        defer { isRunning = false }
        ranking = await OverallRunner.run(progress: { [weak self] fraction in
            Task { @MainActor in self?.progress = fraction }
        }, refresh: refresh)
    }
}
