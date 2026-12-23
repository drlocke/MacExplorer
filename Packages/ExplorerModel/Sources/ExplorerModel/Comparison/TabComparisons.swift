import ExplorerCore
import ExplorerOperations
import Foundation

/// The comparisons of a tab: the shown one and the last few of its history, so Back from a file
/// shows the folder comparison at once with its open folders and its selection (CMP-001).
public final class TabComparisons {
    /// The comparisons kept.
    static let limit = 6

    private unowned let tab: TabModel
    /// The least recently used first.
    private var models: [ComparisonModel] = []

    init(tab: TabModel) { self.tab = tab }

    /// The comparison of a request, created on first use.
    func model(for request: ComparisonRequest) -> ComparisonModel {
        if let index = models.firstIndex(where: { $0.request == request }) {
            if index != models.count - 1 { models.append(models.remove(at: index)) }
            return models[models.count - 1]
        }
        let model = ComparisonModel(request: request, tab: tab)
        models.append(model)
        if models.count > Self.limit { models.removeFirst().stop() }
        return model
    }

    func operationFinished(_ outcome: OperationOutcome) {
        for model in models { model.operationFinished(outcome) }
    }

    func settingsChanged() {
        for model in models { model.settingsChanged() }
    }

    func stopAll() {
        for model in models { model.stop() }
    }
}

/// Serves `.comparison` locations: a comparison has no items of its own, its page shows
/// ``TabModel/comparison``.
final class ComparisonLocationProvider: LocationProvider {
    let identifier = "comparison"

    func handles(_ location: Location) -> Bool { if case .comparison = location { true } else { false } }

    func capabilities(for location: Location) -> LocationCapabilities { LocationCapabilities(supportsFilters: false) }

    func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession { EmptyLocationSession() }
}
