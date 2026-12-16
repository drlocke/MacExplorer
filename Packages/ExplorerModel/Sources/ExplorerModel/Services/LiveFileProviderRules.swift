import ExplorerCore
import ExplorerOperations
import ExplorerSystem
import Foundation

/// The declared user-interaction rules of third-party File Provider domains for the operation
/// engine (MAC-G045): adapts ExplorerSystem's ``FileProviderRuleEvaluator`` (pluginkit discovery,
/// the extension's predicates and strings) to ExplorerOperations' ``FileProviderRuleEvaluating``.
///
/// A domain is a folder of `~/Library/CloudStorage` ("GoogleDrive-alex@example.com",
/// "OneDrive-Personal"); iCloud Drive and local folders have none, because MacExplorer's own
/// warnings cover them (MAC-G041 … MAC-G044).
public nonisolated struct LiveFileProviderRules: FileProviderRuleEvaluating {
    /// The evaluator of the installed extensions' rules.
    public let evaluator: FileProviderRuleEvaluator
    /// The home folder whose `Library/CloudStorage` holds the domains.
    public let homeDirectory: URL

    /// Rules of the domains under `homeDirectory`.
    public init(evaluator: FileProviderRuleEvaluator, homeDirectory: URL) {
        self.evaluator = evaluator
        self.homeDirectory = homeDirectory
    }

    /// The normalized path of `~/Library/CloudStorage`.
    private var cloudStoragePath: String {
        Location.normalizedPath(homeDirectory.modelPath) + "/Library/CloudStorage"
    }

    /// The first path component under `~/Library/CloudStorage` (pure: no I/O).
    public func domain(containing url: URL) -> String? {
        let root = cloudStoragePath
        let path = Location.normalizedPath(url.modelPath)
        guard path.hasPrefix(root + "/") else { return nil }
        let relative = path.dropFirst(root.count + 1)
        guard let first = relative.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: true).first else { return nil }
        return String(first)
    }

    /// The provider's alert for an interaction, in the provider's own words and localization.
    public func alert(for interaction: FileProviderRuleInteraction, inDomain domain: String) async -> FileProviderRuleAlert? {
        guard let action = FileProviderAction(rawValue: interaction.action.rawValue) else { return nil }
        let root = URL(filePath: cloudStoragePath, directoryHint: .isDirectory).appending(component: domain, directoryHint: .isDirectory) // posix-name: the CloudStorage folder’s POSIX name
        let provider = CloudProviderDetector.provider(folderName: domain, root: root)
        let context = FileProviderInteractionContext(
            action: action,
            sourceItems: interaction.sourceItems.map { FileProviderItemInfo(url: $0.url, isFolder: $0.isFolder) },
            destinationItem: interaction.destination.map { FileProviderItemInfo(url: $0.url, isFolder: $0.isFolder) }
        )
        guard let alert = await evaluator.alert(for: context, provider: provider) else { return nil }
        return FileProviderRuleAlert(title: alert.title, message: alert.message, continueTitle: alert.continueButtons.first,
                                     dismissTitle: alert.dismissButton, isDestructive: alert.isDestructive)
    }
}
