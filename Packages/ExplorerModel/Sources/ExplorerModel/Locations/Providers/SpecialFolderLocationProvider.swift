import ExplorerCore
import Foundation

/// The provider of the union folders `Location.special` (DEV-114, D-52): Applications shows
/// /Applications ∪ ~/Applications ∪ /System/Applications, Utilities both Utilities folders. Every
/// root is listed and watched like a folder; the items keep their real URLs, so opening, Quick
/// Look, drags and operations work on the originals. Roots that do not exist contribute nothing.
/// New items, pastes and drops go to /Applications (or /Applications/Utilities).
public final class SpecialFolderLocationProvider: LocationProvider {
    public let identifier = "special"
    /// The folder provider whose dependencies list and watch the roots.
    public let folders: FolderLocationProvider
    /// The table of special folders.
    public var specialFolders: SpecialFolders

    /// A provider over the folder provider's services.
    public init(folders: FolderLocationProvider, specialFolders: SpecialFolders) {
        self.folders = folders
        self.specialFolders = specialFolders
    }

    public func handles(_ location: Location) -> Bool {
        if case .special = location { return true }
        return false
    }

    public func capabilities(for location: Location) -> LocationCapabilities {
        guard case .special(let id) = location else { return .none }
        let destination = specialFolders.pasteDestination(for: id)
        return LocationCapabilities(
            canCreateItems: true, canPaste: true, canRenameItems: true, canMoveItemsToTrash: true, canDeleteItems: true, canCutItems: true,
            dropBehavior: .transfer, pasteDestination: destination, isSpringTarget: true, supportsSearch: true, supportsFilters: true,
            supportsHiddenItems: true, isLive: true, hasSections: false, viewTemplate: .generalItems, itemsComeFromSeveralFolders: true
        )
    }

    public func makeSession(for location: Location, configuration: LocationLoadConfiguration) -> any LocationSession {
        guard case .special(let id) = location else { return EmptyLocationSession() }
        let roots = specialFolders.roots(for: id)
        let dependencies = folders.dependencies
        return UnionLocationSession {
            .success(roots.map { root in
                UnionLocationSession.Member(
                    key: root.modelPath, session: FolderSession(url: root, configuration: configuration, dependencies: dependencies)
                )
            })
        }
    }
}
