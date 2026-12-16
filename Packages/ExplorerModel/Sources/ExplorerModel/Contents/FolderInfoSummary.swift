import ExplorerCore
import ExplorerFileSystem
import Foundation

/// The contents summary of a folder's info tip (VIEW-171): the first five folder and file names
/// in natural order, and — with `view.folderTipSize` on — the size computed within the 1.5 s
/// budget.
///
/// ``AppModel/folderInfoSummary(of:includesHiddenItems:calculatesSize:budget:)`` computes it
/// through the listing service (names only, T0); the info tip adds the dates the item already
/// knows.
public nonisolated struct FolderInfoSummary: Hashable, Sendable {
    /// The number of names listed per kind.
    public static let nameLimit = 5
    /// The time the enumeration may take (VIEW-171).
    public static let defaultBudget: TimeInterval = 1.5

    /// The first folder names in natural order.
    public var folderNames: [String]
    /// The first file names in natural order.
    public var fileNames: [String]
    /// Whether more folders exist than listed.
    public var hasMoreFolders: Bool
    /// Whether more files exist than listed.
    public var hasMoreFiles: Bool
    /// The folder's size, when calculated.
    public var size: Int64?
    /// Whether the budget ran out before the size was complete ("more than 12.3 MB").
    public var sizeIsLowerBound: Bool

    /// A summary.
    public init(folderNames: [String], fileNames: [String], hasMoreFolders: Bool = false, hasMoreFiles: Bool = false, size: Int64? = nil,
                sizeIsLowerBound: Bool = false) {
        self.folderNames = folderNames
        self.fileNames = fileNames
        self.hasMoreFolders = hasMoreFolders
        self.hasMoreFiles = hasMoreFiles
        self.size = size
        self.sizeIsLowerBound = sizeIsLowerBound
    }

    /// Whether the folder has no (visible) items.
    public var isEmpty: Bool { folderNames.isEmpty && fileNames.isEmpty }

    /// The tip lines after the dates: "Size: 12.3 MB" (or "Size: more than 12.3 MB"), then
    /// "Folders: A, B, C", "Files: x.txt, y.txt, …", or "Empty folder".
    public func lines(sizeUnits: SizeFormatter.Units, locale: Locale = LocalizationOverride.formattingLocale) -> [String] {
        var lines: [String] = []
        if let size {
            let text = SizeFormatter(units: sizeUnits, locale: locale).string(fromByteCount: size)
            lines.append(sizeIsLowerBound ? loc("status.folderTip.sizeMoreThan \(text)") : loc("status.folderTip.size \(text)"))
        }
        if isEmpty {
            lines.append(loc("status.folderTip.empty"))
            return lines
        }
        if !folderNames.isEmpty { lines.append(loc("status.folderTip.folders \(Self.list(folderNames, more: hasMoreFolders))")) }
        if !fileNames.isEmpty { lines.append(loc("status.folderTip.files \(Self.list(fileNames, more: hasMoreFiles))")) }
        return lines
    }

    private static func list(_ names: [String], more: Bool) -> String {
        names.joined(separator: ", ") + (more ? ", …" : "")
    }
}

extension AppModel {
    /// The contents summary of a folder's info tip (VIEW-171), `nil` for items that are not
    /// folders, for dataless cloud folders (nothing is enumerated) and when the listing fails.
    ///
    /// - Parameters:
    ///   - folder: the folder item.
    ///   - includesHiddenItems: list hidden items (only while hidden items are shown).
    ///   - calculatesSize: add the size (default: "Display file size information in folder
    ///     tips", `view.folderTipSize`, VIEW-104; never on network volumes, where the tip shows
    ///     names only).
    ///   - budget: the time the enumeration may take; the size is a lower bound when it runs out.
    public func folderInfoSummary(of folder: FileItem, includesHiddenItems: Bool? = nil, calculatesSize: Bool? = nil,
                                  budget: TimeInterval = FolderInfoSummary.defaultBudget) async -> FolderInfoSummary? {
        guard folder.isFolderLike, folder.kind != .package, !folder.flags.contains(.dataless), !VirtualItems.isVirtual(folder) else { return nil }
        let hidden = includesHiddenItems ?? settings[AppSettings.Keys.viewShowHiddenItems]
        let isNetwork = volumePolicy.policy(for: volumes.volume(containing: folder.url)?.volumeClass).isNetworkPolicy
        let wantsSize = (calculatesSize ?? settings[AppSettings.Keys.viewFolderTipSize]) && !isNetwork
        let lister = services.lister
        let natural = NaturalCompare(numeric: settings[AppSettings.Keys.viewNaturalSort], locale: LocalizationOverride.formattingLocale)
        let deadline = Date().addingTimeInterval(max(0, budget))
        return await Self.summarize(folder.url, lister: lister, includesHiddenItems: hidden, calculatesSize: wantsSize, natural: natural,
                                    deadline: deadline)
    }

    /// Lists the folder (names), then walks its subfolders for the size until the deadline.
    nonisolated static func summarize(_ url: URL, lister: any FolderListing, includesHiddenItems: Bool, calculatesSize: Bool,
                                      natural: NaturalCompare, deadline: Date) async -> FolderInfoSummary? {
        let options = ListingOptions(includesHiddenItems: includesHiddenItems)
        var folders: [String] = []
        var files: [String] = []
        var size: Int64 = 0
        var pending: [URL] = []
        do {
            for try await batch in lister.list(url, options: options) {
                for item in batch.items {
                    if item.isFolderLike, item.kind != .package {
                        folders.append(item.displayName)
                        pending.append(item.url)
                    } else {
                        files.append(item.displayName)
                        size += item.size ?? 0
                    }
                }
            }
        } catch {
            return nil
        }
        var isLowerBound = false
        if calculatesSize {
            // Breadth-first over the subfolders until the budget runs out (VIEW-171).
            while let next = pending.popLast() {
                if Date() >= deadline || Task.isCancelled {
                    isLowerBound = true
                    break
                }
                do {
                    for try await batch in lister.list(next, options: options) {
                        for item in batch.items {
                            if item.isFolderLike, item.kind != .package, !item.flags.contains(.dataless) {
                                pending.insert(item.url, at: 0)
                            } else {
                                size += item.size ?? 0
                            }
                        }
                    }
                } catch {
                    continue
                }
            }
        }
        let sortedFolders = natural.sorted(folders)
        let sortedFiles = natural.sorted(files)
        return FolderInfoSummary(
            folderNames: Array(sortedFolders.prefix(FolderInfoSummary.nameLimit)), fileNames: Array(sortedFiles.prefix(FolderInfoSummary.nameLimit)),
            hasMoreFolders: sortedFolders.count > FolderInfoSummary.nameLimit, hasMoreFiles: sortedFiles.count > FolderInfoSummary.nameLimit,
            size: calculatesSize ? size : nil, sizeIsLowerBound: isLowerBound
        )
    }
}
