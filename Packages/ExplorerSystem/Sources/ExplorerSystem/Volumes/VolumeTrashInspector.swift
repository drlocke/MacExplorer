import ExplorerCore
import Foundation

/// What the user's trash on a volume holds (DEVICES-G7).
public struct VolumeTrashSummary: Sendable, Hashable {
    /// The volume.
    public var volumeID: VolumeID
    /// The volume's display name ("KINGSTON").
    public var volumeName: String
    /// The top-level entries of `.Trashes/<uid>` (without `.DS_Store` and `._*`).
    public var itemCount: Int
    /// The allocated size of the entries, `nil` when it could not be computed within the budget.
    public var allocatedSize: Int64?

    public init(volumeID: VolumeID, volumeName: String, itemCount: Int, allocatedSize: Int64?) {
        self.volumeID = volumeID
        self.volumeName = volumeName
        self.itemCount = itemCount
        self.allocatedSize = allocatedSize
    }

    /// Whether the trash is empty.
    public var isEmpty: Bool { itemCount == 0 }
}

/// Counts the trash on removable and external volumes before an eject (DEVICES-G7).
///
/// The check never blocks an eject: a missing trash counts as empty, and any failure while
/// counting skips the check (`nil`). The size is summed within a 1 s budget and omitted when the
/// budget is exceeded. Disk images and network volumes are not checked.
public struct VolumeTrashInspector: Sendable {
    private let rootProbe: any VolumeRootProbing
    private let userID: UInt32
    private let sizeBudget: Duration
    private let queue = DeviceWorkQueue(label: "de.macexplorer.system.trashcheck")

    /// - Parameters:
    ///   - rootProbe: Reads `.Trashes/<uid>` and sizes.
    ///   - userID: The uid of the trash folder (the current user).
    ///   - sizeBudget: The time allowed for summing sizes.
    public init(rootProbe: any VolumeRootProbing = SystemVolumeRootProbe(), userID: UInt32 = getuid(), sizeBudget: Duration = .seconds(1)) {
        self.rootProbe = rootProbe
        self.userID = userID
        self.sizeBudget = sizeBudget
    }

    /// Whether the check applies to a volume: removable and external physical volumes only.
    public static func applies(to volume: VolumeRecord) -> Bool {
        switch volume.kind {
        case .usbDrive, .memoryCard, .externalDisk, .other: volume.isLocal && !volume.isReadOnly
        case .startup, .internalDisk, .diskImage, .network, .optical: false
        }
    }

    /// Whether a trash entry is counted (Finder's helper files are not).
    public static func isCounted(_ name: String) -> Bool {
        name != ".DS_Store" && !name.hasPrefix("._")
    }

    /// The trash summary of a volume; `nil` when the check does not apply or counting failed.
    public func summary(of volume: VolumeRecord) async -> VolumeTrashSummary? {
        guard Self.applies(to: volume) else { return nil }
        let probe = rootProbe
        let uid = userID
        let budget = sizeBudget
        let root = volume.mountPoint
        let name = VolumeNaming.displayName(for: volume)
        let id = volume.id
        return await queue.perform {
            let entries: [URL]
            do {
                entries = try probe.trashEntries(at: root, userID: uid).filter { Self.isCounted($0.lastPathComponent) }
            } catch {
                Log.system.info("The trash of \(root.path, privacy: .private) could not be counted: \(ExplorerError.logDescription(of: error), privacy: .public)")
                return nil
            }
            let deadline = ContinuousClock().now.advanced(by: budget)
            var total: Int64? = 0
            for entry in entries {
                guard let running = total else { break }
                if let size = probe.allocatedSize(of: entry, deadline: deadline) { total = running + size } else { total = nil }
            }
            return VolumeTrashSummary(volumeID: id, volumeName: name, itemCount: entries.count, allocatedSize: total)
        }
    }

    // MARK: Texts (DEVICES-G7)

    /// "The Trash contains 3 items from “KINGSTON”."
    public static func title(for summary: VolumeTrashSummary) -> String {
        loc("eject.trash.title \(summary.itemCount) \(summary.volumeName)")
    }

    /// "They still use 1.20 GB on the drive. If you eject now, they stay on the drive and appear
    /// in the Trash again the next time you connect it." (without the size sentence when the
    /// size is unknown).
    public static func detail(for summary: VolumeTrashSummary, units: SizeFormatter.Units = .binary) -> String {
        guard let size = summary.allocatedSize else { return loc("eject.trash.detailWithoutSize") }
        let formatter = SizeFormatter(units: units, locale: LocalizationOverride.formattingLocale)
        return loc("eject.trash.detail \(formatter.string(fromByteCount: size))")
    }

    /// "The Trash contains items from 2 drives: “KINGSTON” (3 items, 1.20 GB), “SD CARD” (1 item, 20.0 MB)."
    public static func aggregatedTitle(for summaries: [VolumeTrashSummary], units: SizeFormatter.Units = .binary) -> String {
        let formatter = SizeFormatter(units: units, locale: LocalizationOverride.formattingLocale)
        let parts = summaries.map { summary -> String in
            if let size = summary.allocatedSize {
                return loc("eject.trash.aggregatedEntry \(summary.volumeName) \(summary.itemCount) \(formatter.string(fromByteCount: size))")
            }
            return loc("eject.trash.aggregatedEntryWithoutSize \(summary.volumeName) \(summary.itemCount)")
        }
        let separator = loc("eject.trash.listSeparator")
        return loc("eject.trash.aggregatedTitle \(summaries.count) \(parts.joined(separator: separator))")
    }

    /// [Eject] (default).
    public static var ejectButtonTitle: String { loc("eject.trash.eject") }
    /// [Empty and Eject] (destructive, no key equivalent).
    public static var emptyAndEjectButtonTitle: String { loc("eject.trash.emptyAndEject") }
    /// [Eject All].
    public static var ejectAllButtonTitle: String { loc("eject.trash.ejectAll") }
    /// [Empty and Eject All].
    public static var emptyAndEjectAllButtonTitle: String { loc("eject.trash.emptyAndEjectAll") }
    /// [Cancel].
    public static var cancelButtonTitle: String { loc("eject.cancel") }
    /// [ ] Don't ask again (sets `files.trash.ejectWithItems` = keep).
    public static var dontAskAgainTitle: String { loc("eject.trash.dontAskAgain") }
    /// [Eject Anyway] after a partly failed emptying.
    public static var ejectAnywayButtonTitle: String { loc("eject.trash.ejectAnyway") }
}
