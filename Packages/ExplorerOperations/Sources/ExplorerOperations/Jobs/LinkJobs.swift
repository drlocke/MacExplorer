import Darwin
import ExplorerCore
import Foundation

/// Create Alias and Paste Alias (OPS-101, OPS-009, OPS-105, D-11): an alias (bookmark file) for
/// every target, named with the alias style of `files.copyNaming` ("Report.pdf - Alias",
/// "Report.pdf - Alias (2)"; Finder style "Report.pdf alias"), in the target's folder or the
/// given folder; `files.aliasKind = symbolicLink` creates symbolic links instead. When the folder
/// isn't writable the job offers the Desktop. Undo moves the aliases to the Trash.
///
/// The New Alias wizard (OPS-102) names its single alias: ``name`` is the display name typed in
/// step 2, validated like every new name (an invalid one skips the item with an Invalid Name
/// failure) and numbered when taken ("Budget", "Budget (2)").
public struct CreateAliasJob: OperationJob {
    public var targets: [URL]
    /// The folder for the aliases; `nil` puts each next to its target.
    public var destinationFolder: URL?
    /// `.createAlias` or `.pasteAlias`.
    public var kind: FileOperationKind
    /// The display name of the alias when there is exactly one target; `nil` (or several
    /// targets) uses the alias style.
    public var name: String?
    public let services: OperationServices
    private let id = UUID()

    public init(targets: [URL], in destinationFolder: URL? = nil, kind: FileOperationKind = .createAlias, name: String? = nil,
                services: OperationServices) {
        self.targets = targets
        self.destinationFolder = destinationFolder
        self.kind = kind
        self.name = name
        self.services = services
    }

    /// The given name, when it applies (one target).
    var givenName: String? { targets.count == 1 ? name : nil }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, destinationName: destinationFolder.map(FileNameCodec.displayName(of:)),
                          totalItems: targets.count, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [destinationFolder ?? targets.first?.deletingLastPathComponent()].compactMap { $0 } }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("alias", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: job.kind, initial: job.initialProgress)
            var result = CreationOutcome()
            var cancelled = false
            let style: NameGenerator.Style = runtime.settings.files.copyNaming == .finder ? .finder : .windows
            let asSymbolicLink = runtime.settings.files.aliasKind == .symbolicLink
            var desktopAnswer: Bool?
            do {
                for target in job.targets {
                    try runtime.checkpoint()
                    var folder = job.destinationFolder ?? target.deletingLastPathComponent()
                    if access(folder.path, W_OK | X_OK) != 0 {
                        if desktopAnswer == nil {
                            let answer = try runtime.ask(OperationQuestion(.aliasDestinationNotWritable, items: [target]))
                            desktopAnswer = answer.choice == .yes
                        }
                        guard desktopAnswer == true else {
                            result.skipped.append(target)
                            continue
                        }
                        folder = job.services.desktopDirectory
                    }
                    let capability = try? job.services.volumes.capability(for: folder)
                    let generator = NameGenerator(style: style, maximumBytes: capability?.maximumNameLength ?? 255)
                    let candidates: [String]
                    if let given = job.givenName {
                        let rules = capability?.nameRules(windowsRulesEverywhere: runtime.settings.files.windowsNameRulesEverywhere) ?? .apfs
                        let validation = NameValidator.validate(given, rules: rules, isFolder: false)
                        guard validation.isValid, let validName = validation.name else {
                            let error = ExplorerError(.invalidName, url: folder, itemName: given)
                            result.skipped.append(target)
                            result.failures.append(ErrorClassifier.makeFailure(error: error, url: folder, context: FailureContext(phase: .create, role: .destination, operation: job.kind)))
                            continue
                        }
                        candidates = Array(generator.candidates(for: validName, isFolder: false, strategy: .numbered).prefix(10_000))
                    } else {
                        candidates = Array(generator.candidates(for: FileNameCodec.displayName(of: target), isFolder: false, strategy: .aliasSuffix).prefix(10_000))
                    }
                    let attempt = try runtime.attempt(AttemptSubject(source: target, destination: folder)) { _ -> URL in
                        if asSymbolicLink {
                            return try LinkWriter(runtime: runtime).symbolicLink(to: target, in: folder, candidates: candidates)
                        }
                        return try LinkWriter(runtime: runtime).alias(to: target, in: folder, candidates: candidates)
                    }
                    switch attempt {
                    case .done(let url):
                        result.created.append(url)
                        runtime.advance(items: 1, current: url.lastPathComponent)
                    case .elevated:
                        break
                    case .skipped(let failure):
                        result.skipped.append(target)
                        result.failures.append(failure)
                    }
                }
            } catch is CancellationError {
                cancelled = true
            }
            return result.outcome(kind: job.kind, services: job.services, cancelled: cancelled)
        }
    }
}

/// New ▸ Symbolic Link… (OPS-104): a link named like an alias (D-11); relative when the target
/// is in the link's folder or below it, otherwise absolute.
public struct SymbolicLinkJob: OperationJob {
    public var target: URL
    public var folder: URL
    /// The link's display name; `nil` uses the alias name of the target.
    public var name: String?
    public let services: OperationServices
    private let id = UUID()

    public init(target: URL, in folder: URL, name: String? = nil, services: OperationServices) {
        self.target = target
        self.folder = folder
        self.name = name
        self.services = services
    }

    public var kind: FileOperationKind { .createSymbolicLink }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, destinationName: FileNameCodec.displayName(of: folder), totalItems: 1, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [folder] }

    /// The link text: relative for targets in `folder` or below, absolute otherwise.
    public static func linkText(for target: URL, in folder: URL) -> String {
        let targetPath = target.standardizedFileURL.path
        let folderPath = folder.standardizedFileURL.path
        if targetPath.hasPrefix(folderPath + "/") { return String(targetPath.dropFirst(folderPath.count + 1)) }
        return targetPath
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("symlink", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .createSymbolicLink, initial: job.initialProgress)
            var result = CreationOutcome()
            let style: NameGenerator.Style = runtime.settings.files.copyNaming == .finder ? .finder : .windows
            let generator = NameGenerator(style: style)
            let candidates: [String] = if let name = job.name {
                Array(generator.candidates(for: name, isFolder: false, strategy: .numbered).prefix(10_000))
            } else {
                Array(generator.candidates(for: FileNameCodec.displayName(of: job.target), isFolder: false, strategy: .aliasSuffix).prefix(10_000))
            }
            let attempt = try runtime.attempt(AttemptSubject(source: job.target, destination: job.folder)) { _ in
                try LinkWriter(runtime: runtime).symbolicLink(to: job.target, in: job.folder, candidates: candidates)
            }
            switch attempt {
            case .done(let url): result.created.append(url)
            case .elevated: break
            case .skipped(let failure):
                result.skipped.append(job.target)
                result.failures.append(failure)
            }
            return result.outcome(kind: .createSymbolicLink, services: job.services, cancelled: false)
        }
    }
}

/// New Hard Link (D-56 `file.newHardLink`): another name for the same file on the same volume.
/// Folders can't be hard-linked; another volume fails with "cross-device link".
public struct HardLinkJob: OperationJob {
    public var target: URL
    public var folder: URL
    public var name: String?
    public let services: OperationServices
    private let id = UUID()

    public init(target: URL, in folder: URL, name: String? = nil, services: OperationServices) {
        self.target = target
        self.folder = folder
        self.name = name
        self.services = services
    }

    public var kind: FileOperationKind { .createHardLink }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, destinationName: FileNameCodec.displayName(of: folder), totalItems: 1, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [folder] }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("hardlink", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .createHardLink, initial: job.initialProgress)
            var result = CreationOutcome()
            let generator = NameGenerator(style: runtime.settings.files.copyNaming == .finder ? .finder : .windows)
            let candidates = Array(generator.candidates(for: job.name ?? FileNameCodec.displayName(of: job.target), isFolder: false,
                                                        strategy: job.name == nil ? .aliasSuffix : .numbered).prefix(10_000))
            let attempt = try runtime.attempt(AttemptSubject(source: job.target, destination: job.folder)) { _ in
                try LinkWriter(runtime: runtime).hardLink(to: job.target, in: job.folder, candidates: candidates)
            }
            switch attempt {
            case .done(let url): result.created.append(url)
            case .elevated: break
            case .skipped(let failure):
                result.skipped.append(job.target)
                result.failures.append(failure)
            }
            return result.outcome(kind: .createHardLink, services: job.services, cancelled: false)
        }
    }
}

/// Internet shortcuts (OPS-103): `.webloc` (property list `{ URL = "…" }`) on Mac volumes and
/// `.url` (`[InternetShortcut]` + `URL=…` with CRLF) on FAT, exFAT and SMB with
/// `files.internetShortcutFormat = automatic`; `webloc` or `url` force a format. The name comes
/// from the page title or the host, sanitized for the volume.
///
/// The New Alias wizard (OPS-102) passes the name typed in step 2 as ``name``: it is validated
/// like every new name (an invalid one fails with Invalid Name) and gets the format's extension
/// unless it already ends with it.
public struct InternetShortcutJob: OperationJob {
    public var link: URL
    public var title: String?
    public var folder: URL
    /// The display name typed by the user (without or with the extension); `nil` uses the title
    /// or the host.
    public var name: String?
    public let services: OperationServices
    private let id = UUID()

    public init(link: URL, title: String? = nil, in folder: URL, name: String? = nil, services: OperationServices) {
        self.link = link
        self.title = title
        self.folder = folder
        self.name = name
        self.services = services
    }

    public var kind: FileOperationKind { .createInternetShortcut }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, destinationName: FileNameCodec.displayName(of: folder), totalItems: 1, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [folder] }

    /// The file format for a volume.
    public enum Format: String, Hashable, Sendable {
        case webloc
        case url

        public var pathExtension: String { rawValue }
    }

    /// The format per `files.internetShortcutFormat` and the destination's file system.
    public static func format(setting: AppSettings.InternetShortcutFormat, fileSystemType: String) -> Format {
        switch setting {
        case .webloc: .webloc
        case .url: .url
        case .automatic: NameValidator.NameRules.macFileSystems.contains(fileSystemType) ? .webloc : .url
        }
    }

    /// The file contents.
    public static func contents(of link: URL, format: Format) -> Data {
        switch format {
        case .webloc:
            let plist: [String: String] = ["URL": link.absoluteString]
            return (try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)) ?? Data()
        case .url:
            return Data("[InternetShortcut]\r\nURL=\(link.absoluteString)\r\n".utf8)
        }
    }

    /// The base name: the page title, or the host, sanitized for the destination.
    public static func baseName(title: String?, link: URL, rules: NameValidator.NameRules) -> String {
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let raw = trimmedTitle.isEmpty ? (link.host() ?? link.absoluteString) : trimmedTitle
        var sanitized = NameValidator.sanitized(raw.replacingOccurrences(of: "\n", with: " "), rules: rules)
        if rules.family == .mac { sanitized = sanitized.replacingOccurrences(of: ":", with: "-") }
        return NameGenerator.truncated(sanitized, toBytes: 200)
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("internet-shortcut", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .createInternetShortcut, initial: job.initialProgress)
            var result = CreationOutcome()
            let capability = try job.services.volumes.capability(for: job.folder)
            let format = Self.format(setting: runtime.settings.files.internetShortcutFormat, fileSystemType: capability.fileSystemType)
            let rules = capability.nameRules(windowsRulesEverywhere: runtime.settings.files.windowsNameRulesEverywhere)
            let name: String
            if let given = job.name {
                switch LocationFileJob.validatedName(given, pathExtension: format.pathExtension, rules: rules) {
                case .success(let valid): name = valid
                case .failure(let error):
                    result.skipped.append(job.folder)
                    result.failures.append(ErrorClassifier.makeFailure(error: error, url: job.folder,
                                                                      context: FailureContext(phase: .create, role: .destination, operation: .createInternetShortcut)))
                    return result.outcome(kind: .createInternetShortcut, services: job.services, cancelled: false)
                }
            } else {
                name = Self.baseName(title: job.title, link: job.link, rules: rules) + "." + format.pathExtension
            }
            let style: NameGenerator.Style = runtime.settings.files.copyNaming == .finder ? .finder : .windows
            let data = Self.contents(of: job.link, format: format)
            let attempt = try runtime.attempt(AttemptSubject(destination: job.folder)) { _ in
                try NewFileWriter(runtime: runtime).create(in: job.folder, candidates: NewDocumentJob.candidates(for: name, style: style), data: data)
            }
            switch attempt {
            case .done(let url): result.created.append(url)
            case .elevated: break
            case .skipped(let failure):
                result.skipped.append(job.folder)
                result.failures.append(failure)
            }
            return result.outcome(kind: .createInternetShortcut, services: job.services, cancelled: false)
        }
    }
}

/// Location files for addresses that are not web pages (OPS-102): the New Alias wizard turns a
/// server address (`smb://`, `afp://`, `ftp://`, `vnc://` …) into the location file Finder
/// makes for a dragged address, a property list `{ URL = "…" }`. The extension follows the
/// type macOS declares for the scheme (CoreTypes: `afploc`, `ftploc`, `vncloc`, `mailloc`,
/// `newsloc`, `fileloc`; every other scheme, `smb` included, is a generic `inetloc`), so the
/// file shows its kind and opens the address with the scheme's app. The name is the one typed
/// in step 2, validated like every new name, or the host; taken names are numbered.
public struct LocationFileJob: OperationJob {
    public var address: URL
    public var folder: URL
    /// The display name typed by the user (without or with the extension); `nil` uses the host.
    public var name: String?
    public let services: OperationServices
    private let id = UUID()

    public init(address: URL, in folder: URL, name: String? = nil, services: OperationServices) {
        self.address = address
        self.folder = folder
        self.name = name
        self.services = services
    }

    public var kind: FileOperationKind { .createInternetShortcut }

    public var initialProgress: OperationProgress {
        OperationProgress(id: id, kind: kind, phase: .running, destinationName: FileNameCodec.displayName(of: folder), totalItems: 1, totalBytes: 0, startedAt: services.now())
    }

    public var involvedVolumeURLs: [URL] { [folder] }

    /// The extension of the location file for an address, by scheme.
    public static func pathExtension(for address: URL) -> String {
        switch address.scheme?.lowercased() {
        case "afp": "afploc"
        case "ftp", "ftps", "sftp": "ftploc"
        case "vnc": "vncloc"
        case "mailto": "mailloc"
        case "news", "nntp", "snews": "newsloc"
        case "file": "fileloc"
        default: "inetloc"
        }
    }

    /// Whether an address gets a location file rather than an internet shortcut (OPS-103):
    /// everything with a scheme except web pages.
    public static func isLocationAddress(_ address: URL) -> Bool {
        guard let scheme = address.scheme?.lowercased(), !scheme.isEmpty else { return false }
        return scheme != "http" && scheme != "https"
    }

    /// The file contents: an XML property list with the key `URL`.
    public static func contents(of address: URL) -> Data {
        let plist: [String: String] = ["URL": address.absoluteString]
        return (try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)) ?? Data()
    }

    /// A typed name with `pathExtension` appended unless it already ends with it, validated for
    /// the destination (Invalid Name otherwise).
    static func validatedName(_ typed: String, pathExtension: String, rules: NameValidator.NameRules) -> Result<String, ExplorerError> {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = (trimmed as NSString).pathExtension.lowercased() == pathExtension ? trimmed : trimmed + "." + pathExtension
        let validation = NameValidator.validate(named, rules: rules, isFolder: false)
        guard !trimmed.isEmpty, validation.isValid, let name = validation.name else {
            return .failure(ExplorerError(.invalidName, itemName: typed))
        }
        return .success(name)
    }

    public func run(in context: any OperationContext) async throws -> OperationOutcome {
        let job = self
        return try await runBlockingJob("location-file", context: context) {
            let runtime = JobRuntime(context: context, services: job.services, kind: .createInternetShortcut, initial: job.initialProgress)
            var result = CreationOutcome()
            let capability = try job.services.volumes.capability(for: job.folder)
            let rules = capability.nameRules(windowsRulesEverywhere: runtime.settings.files.windowsNameRulesEverywhere)
            let pathExtension = Self.pathExtension(for: job.address)
            let name: String
            if let given = job.name {
                switch Self.validatedName(given, pathExtension: pathExtension, rules: rules) {
                case .success(let valid): name = valid
                case .failure(let error):
                    result.skipped.append(job.folder)
                    result.failures.append(ErrorClassifier.makeFailure(error: error, url: job.folder,
                                                                      context: FailureContext(phase: .create, role: .destination, operation: .createInternetShortcut)))
                    return result.outcome(kind: .createInternetShortcut, services: job.services, cancelled: false)
                }
            } else {
                name = InternetShortcutJob.baseName(title: nil, link: job.address, rules: rules) + "." + pathExtension
            }
            let style: NameGenerator.Style = runtime.settings.files.copyNaming == .finder ? .finder : .windows
            let data = Self.contents(of: job.address)
            let attempt = try runtime.attempt(AttemptSubject(destination: job.folder)) { _ in
                try NewFileWriter(runtime: runtime).create(in: job.folder, candidates: NewDocumentJob.candidates(for: name, style: style), data: data)
            }
            switch attempt {
            case .done(let url): result.created.append(url)
            case .elevated: break
            case .skipped(let failure):
                result.skipped.append(job.folder)
                result.failures.append(failure)
            }
            return result.outcome(kind: .createInternetShortcut, services: job.services, cancelled: false)
        }
    }
}

/// Writes aliases and links through a temp that is published exclusively (OPS-G005).
struct LinkWriter {
    let runtime: JobRuntime

    /// An alias file (`bookmarkData(options: .suitableForBookmarkFile)` +
    /// `URL.writeBookmarkData`), which Finder recognises (`isAliasFileKey`).
    func alias(to target: URL, in folder: URL, candidates: some Sequence<String>) throws -> URL {
        let bookmark = try target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        let tempName = runtime.temporaryNames.next()
        let tempURL = folder.appending(component: tempName) // posix-name: generated temp name
        try URL.writeBookmarkData(bookmark, to: tempURL)
        return try publish(tempName, in: folder, candidates: candidates, isDirectory: false)
    }

    func symbolicLink(to target: URL, in folder: URL, candidates: some Sequence<String>) throws -> URL {
        let posix = runtime.posix
        let directory = try posix.openDirectory(path: folder.path, call: .create)
        let tempName = runtime.temporaryNames.next()
        try posix.makeSymbolicLink(directory.fd, tempName, target: SymbolicLinkJob.linkText(for: target, in: folder))
        return try publish(tempName, in: folder, candidates: candidates, isDirectory: false)
    }

    func hardLink(to target: URL, in folder: URL, candidates: some Sequence<String>) throws -> URL {
        let posix = runtime.posix
        let source = try posix.openDirectory(path: target.deletingLastPathComponent().path, call: .openSource)
        let directory = try posix.openDirectory(path: folder.path, call: .create)
        let tempName = runtime.temporaryNames.next()
        do {
            try posix.makeHardLink(fromDir: source.fd, target.lastPathComponent, toDir: directory.fd, tempName)
        } catch {
            if error.code == EXDEV {
                throw ExplorerError(.crossDeviceLinkUnsupported, url: target, domain: NSPOSIXErrorDomain, code: Int(EXDEV), posixCode: EXDEV)
            }
            throw error
        }
        return try publish(tempName, in: folder, candidates: candidates, isDirectory: false)
    }

    private func publish(_ tempName: String, in folder: URL, candidates: some Sequence<String>, isDirectory: Bool) throws -> URL {
        let posix = runtime.posix
        let capability = try runtime.services.volumes.capability(for: folder)
        let directory = try posix.openDirectory(path: folder.path, call: .create)
        let publisher = Publisher(runtime: runtime)
        var tried = 0
        do {
            for candidate in candidates {
                tried += 1
                let name = FileNameCodec.posix(fromDisplay: candidate)
                do {
                    try publisher.publish(directory: directory.fd, folder: folder.path, tempName: tempName, finalName: name, isDirectory: isDirectory, capability: capability)
                    return folder.appending(component: name) // posix-name: codec output
                } catch {
                    guard TransferWorker.isNameTaken(error), tried < 10_000 else { throw error }
                }
            }
            throw EngineIOError.posix(EEXIST, call: .create, path: folder.path)
        } catch {
            if simulatedCrash(in: error) == nil { _ = unlinkat(directory.fd, tempName, 0) }
            throw error
        }
    }
}
