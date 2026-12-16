import ExplorerCore
import Foundation

/// The archive formats of Create Archive (DEV-088), in the order of the Windows 24H2 sheet
/// (ExplorerCore's remembered-options type, `ui.createArchive.lastOptions`).
public typealias ArchiveCreationFormat = AppSettings.CreateArchiveOptions.Format
/// The compression methods of Create Archive (DEV-088).
public typealias ArchiveCompressionMethod = AppSettings.CreateArchiveOptions.Method
/// The encryption of password-protected ZIPs (DEV-085, DEV-088).
public typealias ZipEncryptionMethod = AppSettings.CreateArchiveOptions.Encryption

public extension AppSettings.CreateArchiveOptions.Format {
    /// The sheet's pop-up title ("tar (Restricted POSIX pax interchange)").
    var localizedTitle: String {
        switch self {
        case .sevenZip: loc("archive.format.sevenZip")
        case .tarGNU: loc("archive.format.tarGNU")
        case .tarPax: loc("archive.format.tarPax")
        case .tarPaxRestricted: loc("archive.format.tarPaxRestricted")
        case .tarUstar: loc("archive.format.tarUstar")
        case .zip: loc("archive.format.zip")
        }
    }

    /// Only ZIP archives can be password-protected (the system libarchive cannot write encrypted 7z).
    var supportsPassword: Bool { self == .zip }

    /// Hard links can be retained only in tar archives.
    var supportsHardLinks: Bool { isTar }

    /// The bsdtar `--format` value (ZIP is written by MacExplorer's own writer).
    internal var bsdtarFormat: String {
        switch self {
        case .sevenZip: "7zip"
        case .tarGNU: "gnutar"
        case .tarPax: "pax"
        case .tarPaxRestricted: "paxr"
        case .tarUstar: "ustar"
        case .zip: "zip"
        }
    }
}

public extension AppSettings.CreateArchiveOptions.Method {
    /// The sheet's pop-up title.
    var localizedTitle: String {
        switch self {
        case .store: loc("archive.method.store")
        case .deflate: loc("archive.method.deflate")
        case .bzip2: loc("archive.method.bzip2")
        case .lzma1: loc("archive.method.lzma1")
        case .lzma2: loc("archive.method.lzma2")
        case .ppmd: loc("archive.method.ppmd")
        case .none: loc("archive.method.none")
        case .gzip: loc("archive.method.gzip")
        case .xz: loc("archive.method.xz")
        case .zstandard: loc("archive.method.zstandard")
        }
    }

    /// The valid compression levels (DEV-088: 0–9 where the method has levels; bzip2 and
    /// Zstandard start at 1; Store and None have only 0).
    var levelRange: ClosedRange<Int> {
        switch self {
        case .store, .none: 0...0
        case .bzip2, .zstandard: 1...9
        default: 0...9
        }
    }

    /// The tooltip of a disabled Zstandard method: "Zstandard needs the “zstd” tool." (DEV-088).
    static var zstandardUnavailableToolTip: String { loc("archive.method.zstandard.unavailable") }

    /// The `7zip:compression` value of bsdtar.
    internal var sevenZipCompression: String? {
        switch self {
        case .store: "copy"
        case .deflate: "deflate"
        case .bzip2: "bzip2"
        case .lzma1: "lzma1"
        case .lzma2: "lzma2"
        case .ppmd: "ppmd"
        case .none, .gzip, .xz, .zstandard: nil
        }
    }
}

public extension AppSettings.CreateArchiveOptions.Encryption {
    /// "AES-256" / "ZipCrypto" (the Create Archive sheet).
    var localizedTitle: String {
        switch self {
        case .aes256: loc("archive.encryption.aes256")
        case .zipCrypto: loc("archive.encryption.zipCrypto")
        }
    }
}

/// Where optional archive tools are found (D-53: Zstandard only with a user-installed `zstd`).
/// The file check is injectable so tests can simulate a Mac with or without the tool.
public struct ArchiveToolLocator: Sendable {
    /// The places a `zstd` executable is looked for.
    public var zstandardCandidates: [String]
    private let isExecutable: @Sendable (String) -> Bool

    public init(
        zstandardCandidates: [String] = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd"],
        isExecutable: @escaping @Sendable (String) -> Bool = { FileManager().isExecutableFile(atPath: $0) }
    ) {
        self.zstandardCandidates = zstandardCandidates
        self.isExecutable = isExecutable
    }

    /// The system bsdtar (libarchive 3.7; D-53).
    public static let bsdtarPath = "/usr/bin/tar"

    /// The first executable `zstd`, `nil` when none is installed.
    public var zstandardPath: String? {
        zstandardCandidates.first { isExecutable($0) }
    }

    /// Whether a method can be used on this Mac.
    public func isAvailable(_ method: ArchiveCompressionMethod) -> Bool {
        method != .zstandard || zstandardPath != nil
    }
}

/// Everything that decides how an archive is written (DEV-086, DEV-087, DEV-088, DEV-091).
public struct ArchiveCreationOptions: Hashable, Sendable {
    public var format: ArchiveCreationFormat
    public var method: ArchiveCompressionMethod
    /// 0–9; clamped to the method's ``ArchiveCompressionMethod/levelRange``.
    public var level: Int
    /// A password (ZIP only); never remembered in the last options (DEV-088).
    public var password: ArchivePassword?
    public var encryption: ZipEncryptionMethod
    /// Store extended attributes, tags and resource forks (`files.archives.includeMacMetadata`):
    /// AppleDouble entries in `__MACOSX/` for ZIP, `--mac-metadata` for tar (DEV-091).
    public var includesMacMetadata: Bool
    public var excludesDSStore: Bool
    /// Store symbolic links as links (`files.archives.storeSymlinks`); otherwise their targets.
    public var retainsSymbolicLinks: Bool
    /// Keep hard links as links (tar only).
    public var retainsHardLinks: Bool

    public init(
        format: ArchiveCreationFormat = .zip,
        method: ArchiveCompressionMethod? = nil,
        level: Int = 6,
        password: ArchivePassword? = nil,
        encryption: ZipEncryptionMethod = .aes256,
        includesMacMetadata: Bool = false,
        excludesDSStore: Bool = true,
        retainsSymbolicLinks: Bool = true,
        retainsHardLinks: Bool = true
    ) {
        self.format = format
        self.method = method ?? format.defaultMethod
        self.level = level
        self.password = password
        self.encryption = encryption
        self.includesMacMetadata = includesMacMetadata
        self.excludesDSStore = excludesDSStore
        self.retainsSymbolicLinks = retainsSymbolicLinks
        self.retainsHardLinks = retainsHardLinks
    }

    /// The options of the Create Archive sheet: its remembered fields plus the metadata check
    /// box and the password, which are not remembered with them.
    public init(sheet: AppSettings.CreateArchiveOptions, includesMacMetadata: Bool, password: ArchivePassword? = nil) {
        let normalized = sheet.normalized()
        self.init(format: normalized.format, method: normalized.method, level: normalized.level, password: password,
                  encryption: normalized.encryption, includesMacMetadata: includesMacMetadata,
                  excludesDSStore: normalized.excludeDSStoreFiles, retainsSymbolicLinks: normalized.retainSymbolicLinks,
                  retainsHardLinks: normalized.retainHardLinks)
    }

    /// Compress to ZIP (DEV-086): deflate level 6 with the archive settings.
    public static func zip(settings: AppSettings) -> ArchiveCreationOptions {
        ArchiveCreationOptions(format: .zip, method: .deflate, level: 6,
                               includesMacMetadata: settings.files.archivesIncludeMacMetadata,
                               retainsSymbolicLinks: settings.files.archivesStoreSymlinks)
    }

    /// Compress to 7z (DEV-087): LZMA2.
    public static func sevenZip(settings: AppSettings) -> ArchiveCreationOptions {
        ArchiveCreationOptions(format: .sevenZip, method: .lzma2, level: 6,
                               retainsSymbolicLinks: settings.files.archivesStoreSymlinks)
    }

    /// Compress to TAR (DEV-087): uncompressed restricted pax.
    public static func tar(settings: AppSettings) -> ArchiveCreationOptions {
        ArchiveCreationOptions(format: .tarPaxRestricted, method: ArchiveCompressionMethod.none, level: 0,
                               includesMacMetadata: settings.files.archivesIncludeMacMetadata,
                               retainsSymbolicLinks: settings.files.archivesStoreSymlinks)
    }

    /// The level actually used.
    public var effectiveLevel: Int {
        min(max(level, method.levelRange.lowerBound), method.levelRange.upperBound)
    }

    /// The file name extension of the result (`zip`, `7z`, `tar`, `tar.gz`, `tar.bz2`, `tar.xz`, `tar.zst`).
    public var fileExtension: String {
        switch format {
        case .zip: "zip"
        case .sevenZip: "7z"
        case .tarGNU, .tarPax, .tarPaxRestricted, .tarUstar:
            switch method {
            case .gzip: "tar.gz"
            case .bzip2: "tar.bz2"
            case .xz: "tar.xz"
            case .zstandard: "tar.zst"
            default: "tar"
            }
        }
    }

    /// The options that Create Archive remembers (`ui.createArchive.lastOptions`): everything
    /// except the password and the metadata setting (DEV-088).
    public var rememberable: AppSettings.CreateArchiveOptions {
        AppSettings.CreateArchiveOptions(format: format, method: method, level: effectiveLevel, encryption: encryption,
                                         retainSymbolicLinks: retainsSymbolicLinks, retainHardLinks: retainsHardLinks,
                                         excludeDSStoreFiles: excludesDSStore)
    }

    /// Checks the combination; throws `unsupported` for a method the format does not offer, a
    /// password on a non-ZIP format, an empty password or a missing `zstd` tool.
    public func validate(tools: ArchiveToolLocator = ArchiveToolLocator()) throws(ExplorerError) {
        guard format.methods.contains(method) else {
            throw ExplorerError(.unsupported, itemName: method.localizedTitle, underlyingDescription: "method not valid for \(format.rawValue)")
        }
        if let password {
            guard format.supportsPassword else {
                throw ExplorerError(.archiveError(.encryptionUnsupported), itemName: format.localizedTitle)
            }
            guard !password.value.isEmpty else { throw ExplorerError(.archiveError(.wrongPassword)) }
        }
        guard tools.isAvailable(method) else {
            throw ExplorerError(.unsupported, itemName: method.localizedTitle, underlyingDescription: ArchiveCompressionMethod.zstandardUnavailableToolTip)
        }
    }
}
