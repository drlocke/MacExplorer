import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation

/// The item object of one outline row (NSOutlineView keeps rows by object identity, so the pane
/// reuses one object per node identity across reloads).
@MainActor
final class NavigationRow: NSObject {
    /// What the row shows.
    enum Content: Equatable {
        /// A node of the tree model.
        case node
        /// "Loading…" under an expanding folder.
        case loading
        /// The folder cannot be read.
        case accessDenied
        /// Listing failed with a message.
        case failed(String)
    }

    /// The node identity (placeholders: the parent's identity plus `#placeholder`).
    let id: String
    /// What the row shows.
    var content: Content
    /// The node (`nil` for placeholders).
    var node: NavigationNode?

    init(id: String, content: Content, node: NavigationNode?) {
        self.id = id
        self.content = content
        self.node = node
    }

    /// Whether the row is a separator.
    var isSeparator: Bool { node?.kind == .separator }

    /// Whether the row is a section heading.
    var isHeading: Bool {
        if case .heading? = node?.kind { return true }
        return false
    }

    /// Whether the row is a placeholder.
    var isPlaceholder: Bool { content != .node }
}

/// What the pane knows about node kinds (context-menu targets, drag sources, accessibility).
@MainActor
enum NavigationNodeFacts {
    /// The context-menu target of a node (Appendix A §5.19).
    static func targetKind(of node: NavigationNode, volumes: VolumeLookup) -> ContextMenuLayout.TargetKind? {
        switch node.kind {
        case .separator, .systemSettings: return nil
        case .heading(.tags): return .navigationTagsHeader
        case .heading(.workspaces), .saveWorkspace: return .navigationWorkspacesHeader
        case .heading(.servers), .newServer: return .serversHeader
        case .heading: return .navigationBackground
        case .workspace: return .navigationWorkspace
        case .server: return .server
        case .serverGroup: return .serverGroup
        case .serverWay: return .serverWay
        case .home, .quickAccessGroup: return .navigationHome
        case .gallery: return .navigationGallery
        case .cloudRoot: return .navigationCloudRoot
        case .pin: return node.isAvailable ? .navigationPin : .navigationMissingPin
        case .frequentFolder, .folder, .archive, .desktopRoot, .systemRoot, .device: return .navigationFolder
        case .thisMac: return .navigationThisMac
        case .volume:
            switch volumes.kind(node.item.url) {
            case .network: return .navigationNetworkVolume
            case .removable: return .navigationRemovableVolume
            case .internal: return .navigationInternalVolume
            }
        case .network: return .navigationNetwork
        case .networkHost, .networkShare: return .navigationNetworkHost
        case .libraries: return .navigationLibrariesRoot
        case .library: return .navigationLibrary
        case .tags, .allTags: return .navigationTagsHeader
        case .tag: return .navigationTag
        case .trash: return .navigationTrash
        }
    }

    /// The volume facts the pane needs without file access.
    struct VolumeLookup {
        enum Kind { case `internal`, removable, network }
        var kind: (URL) -> Kind
        var isEncrypted: (URL) -> Bool
    }

    /// The accessibility value of a row: "current folder", "pinned", "ejectable", "offline" as
    /// applicable, in this order (A11Y-G007), then the capacity of volumes.
    static func accessibilityValue(of node: NavigationNode, isCurrent: Bool, capacity: String?, isCut: Bool = false, isShared: Bool = false) -> String? {
        var parts: [String] = []
        if isCurrent { parts.append(node.kind == .workspace ? loc("navigationPane.workspace.open") : loc("navigationPane.accessibility.currentFolder")) }
        // "cut" / „ausgeschnitten“ like cut items in the list (OPS-002).
        if isCut { parts.append(ItemSpeechFormatter.State.cut.word) }
        // "shared on the network" for folders shared over SMB from this Mac (PANE-016).
        if isShared { parts.append(loc("navigationPane.accessibility.sharedOnNetwork")) }
        // The Model's label carries the pinned, ejectable and availability states after the name.
        let prefix = node.title + ", "
        if node.accessibilityLabel.hasPrefix(prefix) {
            parts.append(String(node.accessibilityLabel.dropFirst(prefix.count)))
        } else if node.isPinned {
            parts.append(loc("navigationPane.accessibility.pinned"))
        }
        if node.status == .disconnected { parts.append(loc("navigationPane.accessibility.offline")) }
        if let capacity { parts.append(capacity) }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    /// "12 gigabytes free of 500 gigabytes" (A11Y-G007): spoken sizes in whole units.
    static func spokenCapacity(free: Int64, total: Int64, units: SizeFormatter.Units, locale: Locale) -> String {
        let freeText = spokenSize(free, units: units, locale: locale)
        let totalText = spokenSize(total, units: units, locale: locale)
        return loc("navigationPane.accessibility.capacity \(freeText) \(totalText)")
    }

    /// A size with its unit spelled out ("12 gigabytes").
    static func spokenSize(_ bytes: Int64, units: SizeFormatter.Units, locale: Locale) -> String {
        let base: Double = units == .binary ? 1024 : 1000
        let storageUnits: [UnitInformationStorage] = [.bytes, .kilobytes, .megabytes, .gigabytes, .terabytes, .petabytes]
        var value = Double(max(0, bytes))
        var index = 0
        while value >= base, index < storageUnits.count - 1 {
            value /= base
            index += 1
        }
        let measurement = Measurement(value: value, unit: storageUnits[index])
        return measurement.formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))).locale(locale))
    }

    /// The trailing status glyph of a cloud node (DEV-062), `nil` without a status.
    static func cloudStatusSymbol(of node: NavigationNode) -> String? {
        guard let status = node.item.cloudStatus else { return nil }
        return CloudBadgeState(status).symbolName
    }

    /// Whether the status glyph shows without hover (`navigation.pane.alwaysShowAvailabilityStatus`,
    /// DEV-063): states that need attention always show.
    static func showsStatusWithoutHover(_ node: NavigationNode, alwaysShows: Bool) -> Bool {
        guard let status = node.item.cloudStatus else { return false }
        if alwaysShows { return true }
        switch status {
        case .downloaded, .pinned: return false
        default: return true
        }
    }
}
