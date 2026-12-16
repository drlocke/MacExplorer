import ExplorerCore
import ExplorerOperations
import Foundation
import UniformTypeIdentifiers

// MARK: - Open as Administrator (Read-Only) (DEV-162)

public extension TabModel {
    /// Whether the tab shows a folder listed with administrator rights: read-only, not live;
    /// Refresh lists it as the user again (the access-denied page returns while access is still
    /// denied).
    var isShowingAdministratorListing: Bool { directory?.isAdministratorListing == true }

    /// Open as Administrator (Read-Only) of the "You don't currently have permission to access
    /// this folder" page: lists `folder` through the administrator helper (the system asks for
    /// the password, with ``NavigationTexts/administratorListingReason(name:)`` as its sentence)
    /// and shows the items read-only in this tab and the tabs that share its folder.
    ///
    /// Throws `cancelled` when the user declines the authentication or the tab no longer shows
    /// `folder` once the helper answered, and the helper's error when it fails; the access-denied
    /// page stays then.
    func showReadOnlyAsAdministrator(_ folder: URL, using privileged: any PrivilegedExecuting) async throws(ExplorerError) {
        guard let model = directory, let shown = folderURL, shown.modelPath == folder.modelPath else {
            throw ExplorerError(.unsupported, url: folder)
        }
        let entries: [PrivilegedDirectoryEntry]
        do {
            entries = try await privileged.listDirectory(folder, reason: NavigationTexts.administratorListingReason(name: FileNameCodec.displayName(of: folder)))
        } catch {
            throw ExplorerError(error, url: folder)
        }
        // The tab went elsewhere while the password was asked for.
        guard directory === model, folderURL?.modelPath == folder.modelPath else { throw ExplorerError(.cancelled, url: folder) }
        model.showAdministratorListing(Self.administratorItems(entries, in: folder))
        app.announcements.announce(Announcement(category: .navigation, key: "administratorListing", text: NavigationTexts.administratorListingNotice,
                                                priority: .low))
    }

    /// The items of an administrator listing: names and folder flags are all `ls` reports, so
    /// the kinds come from the extensions (an `.app` folder is a package), dot names are
    /// hidden, and every item is read-only.
    nonisolated static func administratorItems(_ entries: [PrivilegedDirectoryEntry], in folder: URL) -> [FileItem] {
        entries.map { entry in
            let url = folder.appending(component: entry.name, directoryHint: entry.isDirectory ? .isDirectory : .notDirectory) // posix-name: the name ls printed
            let fileExtension = (entry.name as NSString).pathExtension
            let type: UTType? = entry.isDirectory
                ? (fileExtension.isEmpty ? .folder : UTType(filenameExtension: fileExtension, conformingTo: .directory))
                : UTType(filenameExtension: fileExtension)
            let kind: ItemKind = entry.isDirectory ? (type?.conforms(to: .package) == true ? .package : .folder) : .file
            var flags: ItemFlags = [.readOnly]
            if entry.name.hasPrefix(".") { flags.insert(.hidden) }
            if kind == .package { flags.insert(.package) }
            return FileItem(url: url, name: entry.name, displayName: FileNameCodec.display(entry.name), kind: kind, contentType: type,
                            typeDescription: type?.localizedDescription ?? "", flags: flags)
        }
    }
}

public extension NavigationTexts {
    /// The sentence of the authentication prompt: "MacExplorer wants to show the contents of
    /// “Private”." / „MacExplorer möchte den Inhalt von „Private“ anzeigen.“
    static func administratorListingReason(name: String) -> String { loc("navigation.administrator.reason \(name)") }

    /// "Shown with administrator rights. Read-only." / „Mit Administratorrechten angezeigt.
    /// Schreibgeschützt.“ (announced, and the note the views show above the items).
    static var administratorListingNotice: String { loc("navigation.administrator.notice") }
}
