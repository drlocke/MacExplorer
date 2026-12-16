import Foundation

/// How frequently used folders are ranked (PANE-042, NAV-142). The score is computed on read
/// with the store's injectable clock, so rankings are deterministic in tests.
public struct FrecencyScoring: Hashable, Sendable {
    /// The scoring formula.
    public enum Formula: Hashable, Sendable {
        /// Σ exp(−age / τ) over every recorded visit (PANE-042: τ = 7 days). Each visit fades on
        /// its own, so a burst of old visits loses against a few recent ones.
        case decayedVisitSum(timeConstant: TimeInterval)
        /// visits × exp(−age of the last visit / τ) (the NAV-142 wording: τ = 14 days).
        case decayedCount(timeConstant: TimeInterval)
    }

    /// The formula.
    public var formula: Formula

    public init(_ formula: Formula) {
        self.formula = formula
    }

    /// One day in seconds.
    public static let day: TimeInterval = 86_400

    /// The PANE-042 formula Σ exp(−age / 7 days), used by Home's Quick access, Go ▸ Frequent
    /// Folders, the Dock menu and the AutoSuggest ranking.
    public static let standard = FrecencyScoring(.decayedVisitSum(timeConstant: 7 * day))

    /// The NAV-142 formula visits × exp(−age / 14 days).
    public static let visitCountDecay = FrecencyScoring(.decayedCount(timeConstant: 14 * day))

    /// The score of `visits` at `now`. Future visits (clock changes) count as age 0.
    public func score(visits: [Date], now: Date) -> Double {
        guard !visits.isEmpty else { return 0 }
        switch formula {
        case .decayedVisitSum(let tau):
            let constant = max(tau, 1)
            return visits.reduce(0) { sum, visit in sum + exp(-max(now.timeIntervalSince(visit), 0) / constant) }
        case .decayedCount(let tau):
            let constant = max(tau, 1)
            guard let last = visits.max() else { return 0 }
            return Double(visits.count) * exp(-max(now.timeIntervalSince(last), 0) / constant)
        }
    }

    /// How long a visit can matter before it is pruned: after this age its contribution is below
    /// one millionth.
    public var retention: TimeInterval {
        switch formula {
        case .decayedVisitSum(let tau), .decayedCount(let tau): max(tau, 1) * 14
        }
    }
}
