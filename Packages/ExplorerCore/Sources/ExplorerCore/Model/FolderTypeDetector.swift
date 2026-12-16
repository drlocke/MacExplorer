import Foundation
import UniformTypeIdentifiers

/// Automatic folder type detection (VIEW-072, Appendix B §B.4.4).
///
/// In order: a user choice wins; then an ancestor's subtree rule; then known folders
/// (`~/Documents` → Documents, `~/Pictures` → Pictures, `~/Music` → Music, `~/Movies` →
/// Videos, `~/Downloads` → Downloads, `~/Desktop`, the home folder and volume roots → General
/// items); then content sniffing when enabled and the volume is local fast or rotational: of
/// the first 200 non-hidden direct children, folders and packages are ignored and the files are
/// classified by UTType; a class with **more than 50 %** of the counted files wins, otherwise
/// General items. With no files the result is General items and *undetermined*, so the folder
/// is detected again on the next visit.
///
/// The detector is pure: it reads only the T0/T1 data of the first enumeration batch and never
/// file contents.
public enum FolderTypeDetector {
    /// Where the folder type came from (`ViewSettings.folderTypeSource`, B.4.1).
    public enum Source: String, Sendable, Hashable, Codable, CaseIterable {
        /// A known folder (Documents, Pictures, …).
        case known
        /// Detected from the contents; stored and not re-evaluated.
        case detected
        /// No files seen yet (or detection not possible); detect again on the next visit.
        case undetermined
        /// Chosen in Properties ▸ Customize; never overwritten.
        case user
        /// Inherited from an ancestor's "Also apply this template to all subfolders".
        case subtreeRule
    }

    /// The known folders of the current user (resolved with `FileManager.urls(for:in:)`, so
    /// moved or iCloud-synced folders still match; injectable for tests).
    public struct KnownFolders: Sendable, Hashable {
        /// The home folder.
        public var home: URL?
        /// The Desktop folder.
        public var desktop: URL?
        /// The Documents folder (the Documents template).
        public var documents: URL?
        /// The Downloads folder (the fixed Downloads template).
        public var downloads: URL?
        /// The Pictures folder (the Pictures template).
        public var pictures: URL?
        /// The Music folder (the Music template).
        public var music: URL?
        /// The Movies folder (the Videos template).
        public var movies: URL?
        /// Mount points of volumes (their roots use General items).
        public var volumeRoots: [URL]

        /// Known folders; every folder is optional.
        public init(
            home: URL? = nil, desktop: URL? = nil, documents: URL? = nil, downloads: URL? = nil, pictures: URL? = nil,
            music: URL? = nil, movies: URL? = nil, volumeRoots: [URL] = []
        ) {
            self.home = home
            self.desktop = desktop
            self.documents = documents
            self.downloads = downloads
            self.pictures = pictures
            self.music = music
            self.movies = movies
            self.volumeRoots = volumeRoots
        }

        /// The current user's folders from `FileManager` (path lookups only, no file access).
        public static func standard(fileManager: FileManager = .default) -> KnownFolders {
            func url(_ directory: FileManager.SearchPathDirectory) -> URL? {
                fileManager.urls(for: directory, in: .userDomainMask).first
            }
            return KnownFolders(
                home: fileManager.homeDirectoryForCurrentUser, desktop: url(.desktopDirectory), documents: url(.documentDirectory),
                downloads: url(.downloadsDirectory), pictures: url(.picturesDirectory), music: url(.musicDirectory),
                movies: url(.moviesDirectory), volumeRoots: [URL(fileURLWithPath: "/", isDirectory: true)]
            )
        }

        /// The template of a known folder, `nil` for other folders.
        public func template(for folder: URL) -> PropertyCatalog.ViewTemplate? {
            let path = Self.normalizedPath(folder)
            func matches(_ url: URL?) -> Bool { url.map { Self.normalizedPath($0) == path } ?? false }
            if matches(documents) { return .documents }
            if matches(pictures) { return .pictures }
            if matches(music) { return .music }
            if matches(movies) { return .videos }
            if matches(downloads) { return .downloads }
            if matches(desktop) || matches(home) || volumeRoots.contains(where: { Self.normalizedPath($0) == path }) {
                return .generalItems
            }
            return nil
        }

        static func normalizedPath(_ url: URL) -> String {
            let path = url.standardizedFileURL.path
            return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
        }
    }

    /// The inputs of one detection.
    public struct Input: Sendable {
        /// The folder being opened.
        public var folder: URL
        /// The user's choice (Properties ▸ Customize), if any.
        public var userChoice: FolderType?
        /// The type of the nearest ancestor's subtree rule, if any.
        public var subtreeRuleType: FolderType?
        /// The first enumeration batch (T0/T1 data).
        public var children: [FileItem]
        /// The volume class of the folder.
        public var volumeClass: VolumeClass
        /// `view.autoDetectFolderType`.
        public var autoDetect: Bool
        /// The package being browsed as a folder uses General items (NAV-006).
        public var isPackageContents: Bool
        /// The known folders of the user.
        public var knownFolders: KnownFolders

        /// The inputs of a detection; auto detection is on and the folder is an ordinary local folder by default.
        public init(
            folder: URL, userChoice: FolderType? = nil, subtreeRuleType: FolderType? = nil, children: [FileItem] = [],
            volumeClass: VolumeClass = .localFast, autoDetect: Bool = true, isPackageContents: Bool = false,
            knownFolders: KnownFolders = .standard()
        ) {
            self.folder = folder
            self.userChoice = userChoice
            self.subtreeRuleType = subtreeRuleType
            self.children = children
            self.volumeClass = volumeClass
            self.autoDetect = autoDetect
            self.isPackageContents = isPackageContents
            self.knownFolders = knownFolders
        }
    }

    /// The result of a detection.
    public struct Detection: Sendable, Hashable {
        /// The template to use (`~/Downloads` yields ``PropertyCatalog/ViewTemplate/downloads``).
        public let template: PropertyCatalog.ViewTemplate
        /// Where the template came from.
        public let source: Source

        /// The folder type to store (``FolderType/downloads`` for `~/Downloads`; see
        /// ``PropertyCatalog/ViewTemplate/folderType``).
        public var folderType: FolderType? { template.folderType }

        /// The template identity of the view settings layer (``FolderTemplates/TemplateID``).
        public var templateID: FolderTemplates.TemplateID {
            folderType.map(FolderTemplates.TemplateID.init(folderType:)) ?? .generalItems
        }
    }

    /// The number of direct children inspected (B.4.4).
    public static let sampleSize = 200

    /// Detects the folder type (B.4.4 steps 1–4).
    public static func detect(_ input: Input) -> Detection {
        if let choice = input.userChoice { return Detection(template: PropertyCatalog.ViewTemplate(folderType: choice), source: .user) }
        if let rule = input.subtreeRuleType {
            return Detection(template: PropertyCatalog.ViewTemplate(folderType: rule), source: .subtreeRule)
        }
        if let known = input.knownFolders.template(for: input.folder) { return Detection(template: known, source: .known) }
        if input.isPackageContents { return Detection(template: .generalItems, source: .known) }
        guard input.autoDetect, input.volumeClass.allowsContentSniffing else {
            return Detection(template: .generalItems, source: .undetermined)
        }
        switch classify(input.children) {
        case .noFiles: return Detection(template: .generalItems, source: .undetermined)
        case .majority(let template): return Detection(template: template, source: .detected)
        case .mixed: return Detection(template: .generalItems, source: .detected)
        }
    }

    /// The outcome of content sniffing.
    public enum Classification: Sendable, Hashable {
        /// No file among the sample.
        case noFiles
        /// One class holds more than half of the counted files.
        case majority(PropertyCatalog.ViewTemplate)
        /// No class holds a majority.
        case mixed
    }

    /// Classifies the first ``sampleSize`` non-hidden children (folders and packages ignored).
    public static func classify(_ children: [FileItem]) -> Classification {
        let sample = children.lazy.filter { !$0.isHiddenByFlagOrName }.prefix(sampleSize)
        var counts: [PropertyCatalog.ViewTemplate: Int] = [:]
        var files = 0
        for item in sample where item.kind != .package && !item.sortsAsFolder && !item.flags.contains(.package) {
            files += 1
            if let template = contentClass(of: item) { counts[template, default: 0] += 1 }
        }
        guard files > 0 else { return .noFiles }
        if let (template, count) = counts.max(by: { $0.value < $1.value }), count * 2 > files { return .majority(template) }
        return .mixed
    }

    /// The content class of one file: Pictures, Music, Videos, Documents or `nil`.
    public static func contentClass(of item: FileItem) -> PropertyCatalog.ViewTemplate? {
        let type = item.contentType ?? UTType(filenameExtension: item.fileExtension)
        guard let type else { return nil }
        if type.conforms(to: .image) { return .pictures }
        if type.conforms(to: .audio) && !type.conforms(to: .movie) { return .music }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .videos }
        let identifier = type.identifier
        if type.conforms(to: .text) || type.conforms(to: .pdf) || type.conforms(to: .presentation) || type.conforms(to: .spreadsheet)
            || type.conforms(to: .compositeContent) || type.conforms(to: .rtf) || identifier.hasPrefix("org.openxmlformats.")
            || identifier.hasPrefix("com.microsoft.word") || identifier.hasPrefix("com.microsoft.excel")
            || identifier.hasPrefix("com.microsoft.powerpoint") || identifier.hasPrefix("com.apple.iwork.") {
            return .documents
        }
        return nil
    }
}
