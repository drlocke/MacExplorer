import ExplorerCore
import ExplorerModel
import ExplorerOperations
import Foundation

/// The state of the Create Archive sheet (DEV-088, the Windows 24H2 wizard): destination, name,
/// format, method, level, the link options and the collapsed "More options" (password, macOS
/// metadata, `.DS_Store`). Methods that the format does not offer are disabled, Zstandard also
/// when no `zstd` tool is installed; the password exists only for ZIP. The remembered options
/// never contain the password.
@MainActor
public final class CreateArchiveModel {
    /// The request.
    public let request: CreateArchiveRequest
    /// Finds optional tools (`zstd`).
    public let tools: ArchiveToolLocator
    /// The folder the archive is created in.
    public var destinationFolder: URL
    /// The base name without extension.
    public var baseName: String
    /// The remembered options (normalized after every change).
    public private(set) var options: AppSettings.CreateArchiveOptions
    /// The password (ZIP only).
    public var password = ""
    /// The confirmation of the password.
    public var passwordConfirmation = ""
    /// "Include macOS metadata" (`files.archives.includeMacMetadata` as the initial value).
    public var includesMacMetadata: Bool

    /// The formats in sheet order (7zip, the four tar formats, ZIP).
    public static let formats: [AppSettings.CreateArchiveOptions.Format] = AppSettings.CreateArchiveOptions.Format.allCases
    /// Every method of the Method pop-up: the format's methods in the format's order, then the
    /// others (shown disabled).
    public var methodChoices: [AppSettings.CreateArchiveOptions.Method] {
        let own = options.format.methods
        return own + AppSettings.CreateArchiveOptions.Method.allCases.filter { !own.contains($0) }
    }

    /// A model for `request`.
    public init(request: CreateArchiveRequest, includesMacMetadata: Bool, tools: ArchiveToolLocator = ArchiveToolLocator()) {
        self.request = request
        self.tools = tools
        destinationFolder = request.destinationFolder
        baseName = request.suggestedBaseName
        self.includesMacMetadata = includesMacMetadata
        var options = request.lastOptions.normalized()
        if !tools.isAvailable(options.method) { options.method = options.format.defaultMethod }
        self.options = options.normalized()
    }

    // MARK: Format and method

    /// Chooses a format; its default method is preselected (LZMA2 for 7zip, Deflate for ZIP,
    /// None for tar), like the Windows wizard.
    public func select(format: AppSettings.CreateArchiveOptions.Format) {
        guard format != options.format else { return }
        options.format = format
        options.method = format.defaultMethod
        options = options.normalized()
    }

    /// Chooses a method (ignored when disabled).
    public func select(method: AppSettings.CreateArchiveOptions.Method) {
        guard isEnabled(method) else { return }
        options.method = method
        options.level = min(max(options.level, method.levelRange.lowerBound), method.levelRange.upperBound)
        options = options.normalized()
    }

    /// Whether a method can be chosen for the current format.
    public func isEnabled(_ method: AppSettings.CreateArchiveOptions.Method) -> Bool {
        options.format.methods.contains(method) && tools.isAvailable(method)
    }

    /// The tooltip of a disabled method ("Zstandard needs the “zstd” tool.").
    public func toolTip(for method: AppSettings.CreateArchiveOptions.Method) -> String? {
        method == .zstandard && !tools.isAvailable(method) ? AppSettings.CreateArchiveOptions.Method.zstandardUnavailableToolTip : nil
    }

    /// The levels of the current method.
    public var levelRange: ClosedRange<Int> { options.method.levelRange }

    /// Whether the level can be chosen (Store and None have none).
    public var hasLevel: Bool { options.method.hasLevel }

    /// Chooses a level (clamped to the method's range).
    public func select(level: Int) {
        options.level = min(max(level, levelRange.lowerBound), levelRange.upperBound)
    }

    /// Chooses the ZIP encryption.
    public func select(encryption: AppSettings.CreateArchiveOptions.Encryption) {
        options.encryption = encryption
    }

    /// "Retain symbolic links".
    public var retainsSymbolicLinks: Bool {
        get { options.retainSymbolicLinks }
        set { options.retainSymbolicLinks = newValue }
    }

    /// "Retain hard links" (tar only).
    public var retainsHardLinks: Bool {
        get { options.retainHardLinks }
        set { options.retainHardLinks = newValue }
    }

    /// "Exclude .DS_Store files".
    public var excludesDSStoreFiles: Bool {
        get { options.excludeDSStoreFiles }
        set { options.excludeDSStoreFiles = newValue }
    }

    /// Whether the password rows are offered (ZIP only).
    public var supportsPassword: Bool { options.format.supportsPassword }

    /// Whether hard links can be retained (tar formats).
    public var supportsHardLinks: Bool { options.format.supportsHardLinks }

    // MARK: Result

    /// The extension of the archive (`zip`, `7z`, `tar.gz` …).
    public var fileExtension: String {
        ArchiveCreationOptions(sheet: options, includesMacMetadata: includesMacMetadata).fileExtension
    }

    /// The archive's file name ("Budget.zip").
    public var fileName: String { trimmedBaseName + "." + fileExtension }

    private var trimmedBaseName: String { baseName.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Why the sheet cannot create the archive yet, `nil` when it can.
    public var problem: String? {
        let validation = NameValidator.validate(fileName, rules: .apfs, isFolder: false)
        if trimmedBaseName.isEmpty { return loc("createArchive.problem.name") }
        if let issue = validation.issues.first(where: { !$0.isWarning }) { return issue.localizedDescription }
        if supportsPassword, !password.isEmpty || !passwordConfirmation.isEmpty, password != passwordConfirmation {
            return loc("createArchive.problem.passwordMismatch")
        }
        return nil
    }

    /// Whether [Create] is enabled.
    public var canCreate: Bool { problem == nil }

    /// The result of [Create].
    public var result: CreateArchiveResult {
        let usesPassword = supportsPassword && !password.isEmpty
        return CreateArchiveResult(baseName: trimmedBaseName, options: options, password: usesPassword ? ArchivePassword(password) : nil,
                                   includesMacMetadata: includesMacMetadata)
    }

    /// The destination as the sheet shows it ("~/Documents").
    public func destinationDisplayPath(homeDirectory: URL) -> String {
        let path = destinationFolder.dialogPath
        let home = homeDirectory.dialogPath
        return path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}

/// The state of the Extract Compressed Files sheet (DEV-083): the destination folder and "Show
/// extracted files when complete".
@MainActor
public final class ExtractArchiveModel {
    /// The request.
    public let request: ExtractArchiveRequest
    /// The home folder (`~` in typed paths).
    public let homeDirectory: URL
    /// The destination as typed.
    public var destinationText: String
    /// "Show extracted files when complete".
    public var showsFilesWhenComplete: Bool

    /// A model for `request`.
    public init(request: ExtractArchiveRequest, homeDirectory: URL) {
        self.request = request
        self.homeDirectory = homeDirectory
        destinationText = request.suggestedDestination.dialogPath
        showsFilesWhenComplete = request.showsFilesWhenComplete
    }

    /// The destination folder the text names (`~` expanded, relative paths against the archive's
    /// folder); `nil` for an empty text.
    public var destination: URL? {
        let text = destinationText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let path: String
        if text == "~" {
            path = homeDirectory.dialogPath
        } else if text.hasPrefix("~/") {
            path = homeDirectory.dialogPath + text.dropFirst()
        } else if text.hasPrefix("/") {
            path = text
        } else {
            path = request.archive.deletingLastPathComponent().dialogPath + "/" + text
        }
        return URL(filePath: Location.normalizedPath(path), directoryHint: .isDirectory)
    }

    /// Sets the destination to a chosen folder.
    public func choose(_ folder: URL) {
        destinationText = folder.dialogPath
    }

    /// Why the sheet cannot extract yet.
    public var problem: String? {
        destination == nil ? loc("extract.problem.destination") : nil
    }

    /// The result of [Extract].
    public var result: ExtractArchiveResult? {
        destination.map { ExtractArchiveResult(destination: $0, showsFilesWhenComplete: showsFilesWhenComplete) }
    }
}
