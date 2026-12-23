import CoreGraphics
import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// One item handed to the preview pane (PANE-081): the facts the registry needs to choose a
/// renderer without reading the file. The model builds it from the view's `FileItem` and the
/// item's volume; ``load(url:)`` builds one from the file system (tests, Quick Look helpers).
public struct PreviewItem: Sendable, Hashable, Identifiable {
    public var id: ItemID
    public var url: URL
    /// The name exactly as the view shows it (accessibility label "Preview: <name>").
    public var displayName: String
    public var contentType: UTType?
    public var kind: ItemKind
    /// The logical size (network auto-load limit, truncation messages).
    public var size: Int64?
    public var modificationDate: Date?
    /// A dataless cloud placeholder: nothing is read, the pane offers [Download Now] (PANE-094).
    public var isDataless: Bool
    /// The provider that stores a dataless file ("iCloud Drive", "OneDrive").
    public var cloudProviderName: String?
    /// Whether the file carries `com.apple.quarantine`; `nil` lets the registry probe it (PANE-095).
    public var isQuarantined: Bool?
    /// The performance class of the item's volume (network policy of PANE-099).
    public var volumeClass: VolumeClass
    /// The resolved target of an alias or symbolic link, when the model already knows it.
    public var linkTarget: URL?
    /// The item is listed in a list-only folder (NAV-G026: the folder can be read but not
    /// searched, `DirectoryModel.isLimitedAccess`): only its name is known, so nothing is read
    /// and the pane says why there is no preview.
    public var isLimitedAccess: Bool

    public init(
        id: ItemID? = nil, url: URL, displayName: String? = nil, contentType: UTType? = nil, kind: ItemKind = .file,
        size: Int64? = nil, modificationDate: Date? = nil, isDataless: Bool = false, cloudProviderName: String? = nil,
        isQuarantined: Bool? = nil, volumeClass: VolumeClass = .localFast, linkTarget: URL? = nil, isLimitedAccess: Bool = false
    ) {
        self.id = id ?? ItemID(url: url)
        self.url = url
        self.displayName = displayName ?? url.lastPathComponent
        self.contentType = contentType ?? FileProbe.contentTypeFromExtension(url)
        self.kind = kind
        self.size = size
        self.modificationDate = modificationDate
        self.isDataless = isDataless
        self.cloudProviderName = cloudProviderName
        self.isQuarantined = isQuarantined
        self.volumeClass = volumeClass
        self.linkTarget = linkTarget
        self.isLimitedAccess = isLimitedAccess
    }

    /// The item for a view item. `displayName` is the name as the view shows it (extension
    /// hidden or shown per `view.fileNameExtensions`).
    /// `isLimitedAccess` is the listing folder's `DirectoryModel.isLimitedAccess` (NAV-G026).
    public init(item: FileItem, displayName: String? = nil, volume: VolumeInfo? = nil, cloudProviderName: String? = nil, isLimitedAccess: Bool = false) {
        self.init(
            id: item.id, url: item.url, displayName: displayName ?? item.displayName, contentType: item.contentType, kind: item.kind,
            size: item.size, modificationDate: item.dateModified,
            isDataless: item.flags.contains(.dataless) || item.cloudStatus == .cloudOnly, cloudProviderName: cloudProviderName,
            isQuarantined: item.flags.contains(.quarantined), volumeClass: volume?.volumeClass ?? .localFast, linkTarget: item.linkTarget,
            isLimitedAccess: isLimitedAccess
        )
    }

    /// Builds an item from the file system (metadata only; never downloads a dataless file).
    public static func load(url: URL, volumeClass: VolumeClass = .localFast) async -> PreviewItem {
        await PreviewWork.shared.probe { _ in
            let values = try? url.resourceValues(forKeys: [
                .contentTypeKey, .isDirectoryKey, .isPackageKey, .isSymbolicLinkKey, .isAliasFileKey, .fileSizeKey,
                .contentModificationDateKey, .isVolumeKey,
            ])
            let kind: ItemKind
            if values?.isSymbolicLink == true {
                kind = .symlink
            } else if values?.isAliasFile == true {
                kind = .alias
            } else if values?.isVolume == true {
                kind = .volume
            } else if values?.isPackage == true {
                kind = .package
            } else if values?.isDirectory == true {
                kind = .folder
            } else {
                kind = .file
            }
            return PreviewItem(
                url: url, contentType: values?.contentType ?? FileProbe.contentTypeFromExtension(url), kind: kind,
                size: values?.fileSize.map(Int64.init), modificationDate: values?.contentModificationDate,
                isDataless: FileProbe.isCloudPlaceholder(url), isQuarantined: FileProbe.isQuarantined(url), volumeClass: volumeClass
            )
        }
    }

    /// The lowercased file name extension.
    public var fileExtension: String { url.pathExtension.lowercased() }

    /// Whether the item conforms to a type (content type first, then the extension's type).
    public func conforms(to type: UTType) -> Bool {
        if let contentType, contentType.conforms(to: type) { return true }
        if let byExtension = FileProbe.contentTypeFromExtension(url), byExtension.conforms(to: type) { return true }
        return false
    }

    /// Whether the item is shown as a folder (folders, volumes).
    public var isFolder: Bool { kind == .folder || kind == .volume }

    /// Whether the item is an alias or a symbolic link.
    public var isLink: Bool { kind == .alias || kind == .symlink }
}

/// What the preview pane shows (PANE-081, PANE-097).
public enum PreviewSelection: Sendable, Hashable {
    /// Nothing is selected: "Select a file to preview."
    case none
    /// One item.
    case single(PreviewItem)
    /// Several items; `focused` is the focused (anchor) item, used with `focusedItem`.
    case multiple(count: Int, focused: PreviewItem?)

    /// A selection built from items in view order and the index of the focused item.
    public init(items: [PreviewItem], focusedIndex: Int? = nil) {
        switch items.count {
        case 0: self = .none
        case 1: self = .single(items[0])
        default:
            let focused = focusedIndex.flatMap { items.indices.contains($0) ? items[$0] : nil }
            self = .multiple(count: items.count, focused: focused)
        }
    }
}

/// The settings of the preview pane (Appendix B §B.2.2) in one value.
public struct PreviewSettings: Sendable, Hashable {
    /// `view.showRichPreviews` (PANE-096): off shows only images and the large thumbnail.
    public var showRichPreviews: Bool
    /// `view.preview.blockDownloadedWebFiles` (PANE-095).
    public var blockDownloadedWebFiles: Bool
    /// `view.preview.folderContents` (PANE-097).
    public var folderContents: Bool
    /// `view.preview.multipleSelection` (PANE-097).
    public var multipleSelection: AppSettings.PreviewMultipleSelection
    /// `view.network.previewAutoLoadLimitMB` (PANE-099).
    public var networkAutoLoadLimitMB: Int
    /// How long a render on a network volume may take before "Preview is taking too long." (10 s).
    public var networkTimeout: Duration
    /// The delay before the loading spinner appears (300 ms, PANE-094).
    public var spinnerDelay: Duration
    /// The part of a text file that is read (2 MB, PANE-083).
    public var textByteLimit: Int
    /// The number of CSV rows shown (10,000, PANE-091).
    public var tableRowLimit: Int

    public init(
        showRichPreviews: Bool = true, blockDownloadedWebFiles: Bool = true, folderContents: Bool = false,
        multipleSelection: AppSettings.PreviewMultipleSelection = .summary, networkAutoLoadLimitMB: Int = 50,
        networkTimeout: Duration = .seconds(10), spinnerDelay: Duration = .milliseconds(300),
        textByteLimit: Int = 2 * 1024 * 1024, tableRowLimit: Int = 10_000
    ) {
        self.showRichPreviews = showRichPreviews
        self.blockDownloadedWebFiles = blockDownloadedWebFiles
        self.folderContents = folderContents
        self.multipleSelection = multipleSelection
        self.networkAutoLoadLimitMB = max(0, networkAutoLoadLimitMB)
        self.networkTimeout = networkTimeout
        self.spinnerDelay = spinnerDelay
        self.textByteLimit = max(1024, textByteLimit)
        self.tableRowLimit = max(1, tableRowLimit)
    }

    /// The settings from the app settings.
    public init(settings: AppSettings) {
        self.init(
            showRichPreviews: settings.view.showRichPreviews, blockDownloadedWebFiles: settings.view.previewBlockDownloadedWebFiles,
            folderContents: settings.view.previewFolderContents, multipleSelection: settings.view.previewMultipleSelection,
            networkAutoLoadLimitMB: settings.view.networkPreviewAutoLoadLimitMB
        )
    }

    /// The auto-load limit in bytes.
    public var networkAutoLoadLimitBytes: Int64 { Int64(networkAutoLoadLimitMB) * 1_000_000 }
}

/// The identity of a renderer.
public struct PreviewProviderID: RawRepresentable, Hashable, Sendable, CustomStringConvertible {
    public var rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(_ rawValue: String) { self.rawValue = rawValue }
    public var description: String { rawValue }

    public static let image = PreviewProviderID("image")
    public static let text = PreviewProviderID("text")
    public static let hex = PreviewProviderID("hex")
    public static let pdf = PreviewProviderID("pdf")
    public static let quickLook = PreviewProviderID("quickLook")
    public static let media = PreviewProviderID("media")
    public static let font = PreviewProviderID("font")
    public static let archive = PreviewProviderID("archive")
    public static let folder = PreviewProviderID("folder")
    public static let web = PreviewProviderID("web")
    public static let mail = PreviewProviderID("mail")
    public static let link = PreviewProviderID("link")
    public static let model = PreviewProviderID("model")
    public static let json = PreviewProviderID("json")
    public static let propertyList = PreviewProviderID("propertyList")
    public static let xml = PreviewProviderID("xml")
    public static let table = PreviewProviderID("table")
    public static let markdown = PreviewProviderID("markdown")
    public static let svg = PreviewProviderID("svg")
    public static let gcode = PreviewProviderID("gcode")
    public static let thumbnail = PreviewProviderID("thumbnail")
}

/// Why the pane shows "No preview available." (PANE-094, PANE-087).
public enum PreviewUnsupportedReason: Sendable, Hashable {
    /// No renderer supports the type.
    case noRenderer
    /// A media container the system cannot play (MKV, AVI, WMV, most WebM): with the hint to
    /// open the file in another app.
    case unsupportedMediaFormat
    /// A model format the system cannot load (glTF without a system loader, PANE-092).
    case unsupportedModelFormat
    /// A 3D model file that is cut off or contradicts itself (PANE-092).
    case damagedModel
    /// A 3D model file without triangles (PANE-092).
    case emptyModel
    /// A 3D model above the limits of the preview (PANE-092).
    case complexModel
}

/// Every state of the preview pane (PANE-094, PANE-097, PANE-099).
public enum PreviewState: Sendable {
    /// Nothing selected.
    case empty
    /// A render is running (the spinner appears only after 300 ms).
    case loading
    /// A renderer produced content.
    case content(any PreviewContent)
    /// No renderer, or the format is not supported.
    case unsupported(PreviewUnsupportedReason)
    /// A folder while `view.preview.folderContents` is off: "No preview available." (Windows).
    case folder(URL)
    /// The renderer failed: "…because of an error in the %@ previewer." with [Try Again].
    case error(previewer: String)
    /// A quarantined active format (PANE-095) with [Preview Anyway] and [Open].
    case blockedQuarantine
    /// A file on a network volume above the auto-load limit: [Load Preview] (PANE-099).
    case tooLarge(Int64)
    /// A network render that took longer than 10 s: [Try Again] (PANE-099).
    case timedOut
    /// Several selected items with `multipleSelection = summary`.
    case multiple(Int)
    /// A dataless cloud file: "Download to preview" (DEV-067) above "This file is stored in %@.
    /// Download it to preview." (PANE-094), with [Download Now].
    case offline(provider: String)
    /// The file cannot be read; `privacyProtected` when TCC denied it ([Open Privacy Settings]).
    case noPermission(privacyProtected: Bool)
    /// The item is listed in a list-only folder (NAV-G026): Preview is disabled.
    case limitedAccess

    /// The content, if the state has one.
    public var content: (any PreviewContent)? {
        if case .content(let content) = self { return content }
        return nil
    }

    /// A stable name of the state (tests, logging).
    public var name: String {
        switch self {
        case .empty: "empty"
        case .loading: "loading"
        case .content(let content): "content.\(content.providerID.rawValue)"
        case .unsupported: "unsupported"
        case .folder: "folder"
        case .error: "error"
        case .blockedQuarantine: "blockedQuarantine"
        case .tooLarge: "tooLarge"
        case .timedOut: "timedOut"
        case .multiple: "multiple"
        case .offline: "offline"
        case .noPermission: "noPermission"
        case .limitedAccess: "limitedAccess"
        }
    }
}

/// A button of a state message.
public enum PreviewStateAction: String, Sendable, Hashable, CaseIterable {
    case tryAgain
    case downloadNow
    case openPrivacySettings
    case previewAnyway
    case open
    case loadPreview

    /// The localized button title.
    public var title: String {
        switch self {
        case .tryAgain: loc("preview.action.tryAgain")
        case .downloadNow: loc("preview.action.downloadNow")
        case .openPrivacySettings: loc("preview.action.openPrivacySettings")
        case .previewAnyway: loc("preview.action.previewAnyway")
        case .open: loc("preview.action.open")
        case .loadPreview: loc("preview.action.loadPreview")
        }
    }
}

/// How a non-content state is drawn: a large symbol, a centred secondary message, an optional
/// hint and buttons (PANE-094).
public struct PreviewStatePresentation: Sendable, Hashable {
    public var symbolName: String
    public var message: String
    public var detail: String?
    public var actions: [PreviewStateAction]
    /// Whether a spinner replaces the symbol.
    public var showsSpinner: Bool

    public init(symbolName: String, message: String, detail: String? = nil, actions: [PreviewStateAction] = [], showsSpinner: Bool = false) {
        self.symbolName = symbolName
        self.message = message
        self.detail = detail
        self.actions = actions
        self.showsSpinner = showsSpinner
    }
}

extension PreviewState {
    /// The presentation of a non-content state; `nil` for `.content`. `sizeFormatter` formats
    /// the too-large size (D-02).
    public func presentation(sizeFormatter: SizeFormatter = SizeFormatter(locale: LocalizationOverride.formattingLocale)) -> PreviewStatePresentation? {
        switch self {
        case .content:
            return nil
        case .empty:
            return PreviewStatePresentation(symbolName: "doc.viewfinder", message: loc("preview.state.empty"))
        case .loading:
            return PreviewStatePresentation(symbolName: "hourglass", message: loc("preview.state.loading"), showsSpinner: true)
        case .unsupported(let reason):
            let detail: String? = switch reason {
            case .noRenderer: nil
            case .unsupportedMediaFormat, .unsupportedModelFormat: loc("preview.state.unsupported.openInOtherApp")
            case .damagedModel: loc("preview.state.unsupported.damagedModel")
            case .emptyModel: loc("preview.state.unsupported.emptyModel")
            case .complexModel: loc("preview.state.unsupported.complexModel")
            }
            return PreviewStatePresentation(symbolName: "doc.questionmark", message: loc("preview.state.noPreview"), detail: detail)
        case .folder:
            return PreviewStatePresentation(symbolName: "folder", message: loc("preview.state.noPreview"))
        case .error(let previewer):
            return PreviewStatePresentation(symbolName: "exclamationmark.triangle", message: loc("preview.state.error \(previewer)"), actions: [.tryAgain])
        case .blockedQuarantine:
            return PreviewStatePresentation(symbolName: "exclamationmark.shield", message: loc("preview.state.blockedQuarantine"),
                                            actions: [.previewAnyway, .open])
        case .tooLarge(let size):
            return PreviewStatePresentation(symbolName: "arrow.down.doc", message: loc("preview.state.tooLarge \(sizeFormatter.string(fromByteCount: size))"),
                                            actions: [.loadPreview])
        case .timedOut:
            return PreviewStatePresentation(symbolName: "clock.badge.exclamationmark", message: loc("preview.state.timedOut"), actions: [.tryAgain])
        case .multiple(let count):
            return PreviewStatePresentation(symbolName: "square.stack", message: loc("preview.state.multiple \(count)"))
        case .offline(let provider):
            // DEV-067: "Download to preview" with [Download Now] (D-13); PANE-094's sentence
            // names the provider below it.
            return PreviewStatePresentation(symbolName: "icloud.and.arrow.down", message: loc("preview.state.downloadToPreview"),
                                            detail: loc("preview.state.offline \(provider)"), actions: [.downloadNow])
        case .noPermission(let privacyProtected):
            return PreviewStatePresentation(symbolName: "lock", message: loc("preview.state.noPermission"),
                                            actions: privacyProtected ? [.openPrivacySettings] : [])
        case .limitedAccess:
            return PreviewStatePresentation(symbolName: "lock.slash", message: loc("preview.state.noPreview"),
                                            detail: loc("preview.state.limitedAccess"))
        }
    }
}

/// The session allow-lists of the preview pane and the Quick Look panel (MAC-G010, PANE-086,
/// PANE-095): [Preview Anyway] and [Load Remote Content] apply to one file for the session and
/// are cleared at quit. The model shares one instance with its `QuickLookItemResolver`.
public final class PreviewSessionPermissions: Sendable {
    private struct State {
        var previewAnyway: Set<String> = []
        var remoteContent: Set<String> = []
    }

    private let state = Mutex(State())

    public init() {}

    /// "Preview Anyway" was chosen for a quarantined file.
    public func allowPreview(of url: URL) { state.withLock { _ = $0.previewAnyway.insert(Self.key(url)) } }

    /// Whether "Preview Anyway" was chosen for the file in this session.
    public func isPreviewAllowed(for url: URL) -> Bool { state.withLock { $0.previewAnyway.contains(Self.key(url)) } }

    /// "Load Remote Content" was chosen for an HTML, Markdown or mail preview.
    public func allowRemoteContent(for url: URL) { state.withLock { _ = $0.remoteContent.insert(Self.key(url)) } }

    /// Whether remote content may load for the file in this session.
    public func isRemoteContentAllowed(for url: URL) -> Bool { state.withLock { $0.remoteContent.contains(Self.key(url)) } }

    /// Forgets everything (quit, tests).
    public func reset() { state.withLock { $0 = State() } }

    private static func key(_ url: URL) -> String { url.standardizedFileURL.path }
}
