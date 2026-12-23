import AppKit
import ExplorerCore
import Foundation
import Synchronization
import UniformTypeIdentifiers

/// A shortcut of the Shortcuts app, as `/usr/bin/shortcuts list --show-identifiers` reports it
/// (CMD-195, Settings ▸ Integrations ▸ Quick Actions).
public struct ShortcutInfo: Sendable, Hashable, Identifiable {
    /// The shortcut's name: what the Settings list shows, what `CustomActionsStore` stores in
    /// its enabled list and what `shortcuts run` receives.
    public var name: String
    /// The shortcut's identifier (a UUID) when the tool reported one.
    public var identifier: String?

    /// A shortcut named `name`.
    public init(name: String, identifier: String? = nil) {
        self.name = name
        self.identifier = identifier
    }

    public var id: String { identifier ?? name }
}

/// An Automator Quick Action or Service (`~/Library/Services/*.workflow`) that accepts files or
/// folders (CMD-195).
public struct AutomatorWorkflow: Sendable, Hashable, Identifiable {
    /// The `.workflow` bundle.
    public var url: URL
    /// The menu title (`NSMenuItem.default` of the bundle's `NSServices` entry, otherwise the
    /// bundle name without its extension).
    public var name: String
    /// The UTType identifiers of the items the workflow accepts; `public.item` accepts files and
    /// folders.
    public var acceptedContentTypes: [String]
    /// The icon the workflow declares (an AppKit image name such as `NSActionTemplate`, or an SF
    /// Symbol name), if any.
    public var iconName: String?

    /// A workflow description.
    public init(url: URL, name: String, acceptedContentTypes: [String], iconName: String? = nil) {
        self.url = url
        self.name = name
        self.acceptedContentTypes = acceptedContentTypes
        self.iconName = iconName
    }

    public var id: String { url.standardizedFileURL.path }

    /// Whether every item type conforms to one of the accepted types (an empty target never
    /// matches: Quick Actions always receive items).
    public func accepts(_ contentTypes: [UTType]) -> Bool {
        guard !contentTypes.isEmpty else { return false }
        let accepted = acceptedContentTypes.compactMap { UTType($0) }
        guard !accepted.isEmpty else { return false }
        return contentTypes.allSatisfy { type in accepted.contains { type.conforms(to: $0) } }
    }
}

/// The system part of Quick Actions ▸ for one target, in menu order: the enabled Shortcuts, then
/// the matching Automator workflows. The Commands package appends the custom actions of
/// `CustomActionsStore` (CMD-195).
public struct QuickActionMenu: Sendable, Hashable {
    /// The enabled Shortcuts that still exist, in the user's order.
    public var shortcuts: [ShortcutInfo]
    /// The Automator workflows that accept every target item, sorted by name.
    public var workflows: [AutomatorWorkflow]

    /// A menu.
    public init(shortcuts: [ShortcutInfo] = [], workflows: [AutomatorWorkflow] = []) {
        self.shortcuts = shortcuts
        self.workflows = workflows
    }

    /// Whether neither Shortcuts nor workflows are offered.
    public var isEmpty: Bool { shortcuts.isEmpty && workflows.isEmpty }
}

/// Lists and runs Quick Actions (CMD-195): Shortcuts through `/usr/bin/shortcuts`, Automator
/// workflows of the Services folders through `/usr/bin/automator`, and the shell commands of
/// custom actions.
///
/// Every tool runs through ``ProcessRunning`` with argument arrays; file names are never
/// interpolated into a shell command (custom action templates quote every substituted path, see
/// `CustomAction.commandLine` in ExplorerStores). Nothing runs without an explicit user choice.
/// The Shortcuts list is cached until ``invalidateShortcuts()`` (called when the Settings
/// change) and the workflow list until a Services folder or a workflow bundle changes.
public final class QuickActionService: Sendable {
    /// The Shortcuts command-line tool.
    public static let shortcutsToolURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
    /// The Automator command-line tool.
    public static let automatorToolURL = URL(fileURLWithPath: "/usr/bin/automator")
    /// The shell of custom actions (`/bin/zsh -lc <command line>`).
    public static let shellURL = URL(fileURLWithPath: "/bin/zsh")
    /// The time `shortcuts list` may take.
    public static let listTimeout: Duration = .seconds(10)
    /// The number of error output lines a failure alert shows.
    public static let maximumErrorLines = 5
    /// The Automator workflow type of Quick Actions and Services.
    public static let servicesWorkflowType = "com.apple.Automator.servicesMenu"
    /// The app a workflow may be restricted to and still be offered (MacExplorer replaces it).
    public static let finderBundleIdentifier = "com.apple.finder"

    /// The Services folders searched for workflows: the user's, then the computer's.
    public static func defaultServicesFolders(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        [
            homeDirectory.appendingPathComponent("Library/Services", isDirectory: true),
            URL(fileURLWithPath: "/Library/Services", isDirectory: true),
        ]
    }

    private struct Cache {
        var shortcuts: [ShortcutInfo]?
        var workflowSignature: [String: Date]?
        var workflows: [AutomatorWorkflow] = []
    }

    private let processRunner: any ProcessRunning
    private let servicesFolders: [URL]
    private let environment: [String: String]?
    private let shortcutsTool: URL
    private let automatorTool: URL
    private let cache = Mutex(Cache())
    private let queue = IntegrationSupport.makeQueue("quickActions")

    /// - Parameters:
    ///   - processRunner: runs `shortcuts`, `automator` and custom commands.
    ///   - servicesFolders: the folders with `.workflow` bundles (tests inject temporary folders).
    ///   - environment: extra environment variables of every run (tests set `HOME`).
    ///   - shortcutsTool: the Shortcuts tool (tests inject a fake).
    ///   - automatorTool: the Automator tool (tests inject a fake).
    public init(
        processRunner: any ProcessRunning = ProcessRunner(),
        servicesFolders: [URL] = QuickActionService.defaultServicesFolders(),
        environment: [String: String]? = nil,
        shortcutsTool: URL = QuickActionService.shortcutsToolURL,
        automatorTool: URL = QuickActionService.automatorToolURL
    ) {
        self.processRunner = processRunner
        self.servicesFolders = servicesFolders
        self.environment = environment
        self.shortcutsTool = shortcutsTool
        self.automatorTool = automatorTool
    }

    // MARK: - Shortcuts

    /// Every shortcut the Shortcuts app reports (the Settings list). The result is cached;
    /// `refresh` reads it again (the Settings tab passes `true` when it opens). A missing or
    /// failing tool yields an empty list and a log entry.
    public func availableShortcuts(refresh: Bool = false) async -> [ShortcutInfo] {
        if !refresh, let cached = cache.withLock({ $0.shortcuts }) { return cached }
        let request = ProcessRequest(executable: shortcutsTool, arguments: ["list", "--show-identifiers"],
                                     environment: environment, timeout: Self.listTimeout)
        let shortcuts: [ShortcutInfo]
        do {
            let result = try await processRunner.run(request).checked(tool: shortcutsTool.lastPathComponent)
            shortcuts = Self.parseShortcutList(result.standardOutputText)
        } catch {
            let explorerError = ExplorerError(error, url: shortcutsTool)
            Log.system.error("Listing Shortcuts failed: \(explorerError.kind.classID, privacy: .public)")
            return []
        }
        cache.withLock { $0.shortcuts = shortcuts }
        return shortcuts
    }

    /// Forgets the cached Shortcuts list (Settings changed, app activation).
    public func invalidateShortcuts() {
        cache.withLock { $0.shortcuts = nil }
    }

    /// Parses `shortcuts list [--show-identifiers]` output: one shortcut per line, optionally
    /// followed by ` (<UUID>)`. Empty lines are skipped; duplicate lines are kept once.
    public static func parseShortcutList(_ text: String) -> [ShortcutInfo] {
        var seen = Set<String>()
        var result: [ShortcutInfo] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            let shortcut = parseShortcutLine(line)
            guard seen.insert(shortcut.id).inserted else { continue }
            result.append(shortcut)
        }
        return result
    }

    private static func parseShortcutLine(_ line: String) -> ShortcutInfo {
        guard line.hasSuffix(")"), let open = line.lastIndex(of: "(") else { return ShortcutInfo(name: line) }
        let identifier = String(line[line.index(after: open) ..< line.index(before: line.endIndex)])
        let name = line[..<open].trimmingCharacters(in: .whitespaces)
        guard UUID(uuidString: identifier) != nil, !name.isEmpty else { return ShortcutInfo(name: line) }
        return ShortcutInfo(name: name, identifier: identifier)
    }

    /// Runs a shortcut with the items as input:
    /// `/usr/bin/shortcuts run <name> --input-path <item> --input-path <item> …`.
    public func runShortcut(named name: String, with inputs: [URL]) async throws(ExplorerError) {
        try await runShortcut(named: name, with: inputs, timeout: nil)
    }

    /// The same with a time limit (automatic rules, RULE-005: a shortcut that waits must not block
    /// the other rules); `nil` = none.
    public func runShortcut(named name: String, with inputs: [URL], timeout: Duration?) async throws(ExplorerError) {
        var arguments = ["run", name]
        for input in inputs { arguments += ["--input-path", input.path] }
        try await run(ProcessRequest(executable: shortcutsTool, arguments: arguments, environment: environment, timeout: timeout),
                      actionName: name)
    }

    // MARK: - Automator workflows

    /// The workflows of the Services folders that accept files or folders, sorted by name. The
    /// list is cached until a Services folder or a workflow bundle changes.
    public func workflows() async -> [AutomatorWorkflow] {
        let folders = servicesFolders
        let signature = await IntegrationSupport.run(on: queue) { Self.signature(of: folders) }
        if let cached = cache.withLock({ $0.workflowSignature == signature ? $0.workflows : nil }) { return cached }
        let workflows = await IntegrationSupport.run(on: queue) { Self.loadWorkflows(in: folders) }
        cache.withLock {
            $0.workflowSignature = signature
            $0.workflows = workflows
        }
        return workflows
    }

    /// The workflows that accept every item of the given types.
    public func workflows(accepting contentTypes: [UTType]) async -> [AutomatorWorkflow] {
        await workflows().filter { $0.accepts(contentTypes) }
    }

    /// Runs a workflow with the items as input: `/usr/bin/automator -i <item> <workflow>`; several
    /// items are passed on standard input (`-i -`, one path per line), and when a path contains a
    /// line break the workflow runs once per item.
    public func runWorkflow(_ workflow: AutomatorWorkflow, with inputs: [URL]) async throws(ExplorerError) {
        for request in Self.automatorRequests(tool: automatorTool, workflow: workflow.url, inputs: inputs, environment: environment) {
            try await run(request, actionName: workflow.name)
        }
    }

    /// The `automator` invocations for a workflow and its input items.
    static func automatorRequests(tool: URL, workflow: URL, inputs: [URL], environment: [String: String]?) -> [ProcessRequest] {
        func request(_ arguments: [String], standardInput: Data? = nil) -> ProcessRequest {
            ProcessRequest(executable: tool, arguments: arguments, environment: environment, standardInput: standardInput, timeout: nil)
        }
        let paths = inputs.map(\.path)
        switch paths.count {
        case 0:
            return [request([workflow.path])]
        case 1:
            return [request(["-i", paths[0], workflow.path])]
        default:
            if paths.contains(where: { $0.contains("\n") || $0.contains("\r") }) {
                return paths.map { request(["-i", $0, workflow.path]) }
            }
            let lines = paths.map { $0 + "\n" }.joined()
            return [request(["-i", "-", workflow.path], standardInput: Data(lines.utf8))]
        }
    }

    // MARK: - Menu

    /// The system Quick Actions for a target: the enabled Shortcuts (in `enabledShortcuts` order,
    /// hidden when the Shortcuts app no longer reports them) and the workflows that accept every
    /// item. For the background of a folder the target is the folder itself.
    public func menu(for items: [URL], enabledShortcuts: [String]) async -> QuickActionMenu {
        guard !items.isEmpty else { return QuickActionMenu() }
        var shortcuts: [ShortcutInfo] = []
        if !enabledShortcuts.isEmpty {
            let available = await availableShortcuts()
            var byName: [String: ShortcutInfo] = [:]
            for shortcut in available where byName[shortcut.name] == nil { byName[shortcut.name] = shortcut }
            var seen = Set<String>()
            for name in enabledShortcuts where seen.insert(name).inserted {
                if let shortcut = byName[name] { shortcuts.append(shortcut) }
            }
        }
        let types = await IntegrationSupport.run(on: queue) { items.map(Self.contentType(of:)) }
        let workflows = await workflows(accepting: types)
        return QuickActionMenu(shortcuts: shortcuts, workflows: workflows)
    }

    /// The content type of an item for filter matching: its declared type, otherwise the type of
    /// its extension, otherwise `public.folder` or `public.data`.
    static func contentType(of url: URL) -> UTType {
        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .isDirectoryKey])
        if let type = values?.contentType { return type }
        if values?.isDirectory == true || url.hasDirectoryPath { return .folder }
        if !url.pathExtension.isEmpty, let type = UTType(filenameExtension: url.pathExtension) { return type }
        return .data
    }

    // MARK: - Markup (MAC-G009)

    /// The sharing service of the system Markup extension.
    public static let markupServiceName = NSSharingService.Name("com.apple.MarkupUI.Markup")

    /// Whether Quick Actions ▸ lists Markup for the items: the system Markup extension exists and
    /// accepts them (images and PDFs). Otherwise the Commands package offers Open With ▸ Preview.
    @MainActor
    public static func canMarkup(_ items: [URL]) -> Bool {
        guard !items.isEmpty, let service = NSSharingService(named: markupServiceName) else { return false }
        return service.canPerform(withItems: items)
    }

    /// Opens the items in the system Markup extension; `false` (nothing happens) when it is not
    /// available for them.
    @MainActor
    @discardableResult
    public static func markup(_ items: [URL]) -> Bool {
        guard !items.isEmpty, let service = NSSharingService(named: markupServiceName), service.canPerform(withItems: items) else {
            return false
        }
        service.perform(withItems: items)
        Log.system.info("Opened \(items.count, privacy: .public) items in Markup")
        return true
    }

    // MARK: - Custom actions

    /// Runs the command of a custom action (for a shell template: `/bin/zsh` with
    /// `["-lc", <command line>]` in the current folder, as `CustomAction.invocation` returns it).
    /// A non-zero exit status throws ``ExplorerError`` `processFailed` naming the action, with the
    /// first lines of the error output as the underlying description (see
    /// ``failureText(for:actionName:)``).
    public func runCustomCommand(named actionName: String, executable: URL, arguments: [String], workingDirectory: URL) async throws(ExplorerError) {
        try await runCustomCommand(named: actionName, executable: executable, arguments: arguments, workingDirectory: workingDirectory, timeout: nil)
    }

    /// The same with a time limit (automatic rules, RULE-005); `nil` = none.
    public func runCustomCommand(named actionName: String, executable: URL, arguments: [String], workingDirectory: URL,
                                 timeout: Duration?) async throws(ExplorerError) {
        let request = ProcessRequest(executable: executable, arguments: arguments, environment: environment,
                                     currentDirectory: workingDirectory, timeout: timeout)
        try await run(request, actionName: actionName)
    }

    /// The alert of a failed Quick Action: "“Name” failed with exit status 3." (a signal number
    /// when the process was terminated) with the first lines of the error output as details, or
    /// "“Name” couldn’t be run." when the tool did not start.
    public static func failureText(for error: ExplorerError, actionName: String) -> (message: String, details: String?) {
        let details = error.underlyingDescription.flatMap { $0.isEmpty ? nil : $0 }
        if case .processFailed(let status) = error.kind, status >= 0 {
            return (loc("quickActions.failed \(actionName) \(Int64(status))"), details)
        }
        return (loc("quickActions.couldNotRun \(actionName)"), details)
    }

    /// The first ``maximumErrorLines`` non-empty lines of a tool's error output.
    static func errorExcerpt(_ text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .prefix(maximumErrorLines)
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    // MARK: - Running

    private func run(_ request: ProcessRequest, actionName: String) async throws(ExplorerError) {
        let result: ProcessResult
        do {
            result = try await processRunner.run(request)
        } catch {
            var explorerError = ExplorerError(error, url: request.executable)
            if explorerError.itemName == nil { explorerError.itemName = actionName }
            Log.system.error("Quick Action \(actionName, privacy: .private) did not run: \(explorerError.kind.classID, privacy: .public)")
            throw explorerError
        }
        guard result.succeeded else {
            Log.system.error("Quick Action \(actionName, privacy: .private) failed with status \(result.exitStatus, privacy: .public)")
            throw ExplorerError(.processFailed(exitStatus: result.exitStatus), itemName: actionName, domain: "de.macexplorer.QuickAction",
                                code: Int(result.exitStatus), underlyingDescription: Self.errorExcerpt(result.standardErrorText))
        }
        Log.system.info("Ran Quick Action \(actionName, privacy: .private)")
    }

    // MARK: - Workflow discovery

    /// The change signature of the Services folders: each folder's and each workflow's
    /// description files' modification dates.
    static func signature(of folders: [URL]) -> [String: Date] {
        var signature: [String: Date] = [:]
        let fileManager = FileManager.default
        for folder in folders {
            guard let date = modificationDate(folder) else { continue }
            signature[folder.path] = date
            let bundles = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for bundle in bundles where bundle.pathExtension.lowercased() == "workflow" {
                for file in ["Contents/Info.plist", "Contents/document.wflow"] {
                    let url = bundle.appendingPathComponent(file) // posix-name: fixed bundle-relative paths
                    if let date = modificationDate(url) { signature[url.path] = date }
                }
            }
        }
        return signature
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Every file-accepting workflow of the folders, sorted by name (localized standard order).
    static func loadWorkflows(in folders: [URL]) -> [AutomatorWorkflow] {
        var result: [AutomatorWorkflow] = []
        var seen = Set<String>()
        for folder in folders {
            let bundles = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for bundle in bundles where bundle.pathExtension.lowercased() == "workflow" {
                guard let workflow = workflow(at: bundle), seen.insert(workflow.id).inserted else { continue }
                result.append(workflow)
            }
        }
        return result.sorted { lhs, rhs in
            let order = lhs.name.localizedStandardCompare(rhs.name)
            return order == .orderedSame ? lhs.id < rhs.id : order == .orderedAscending
        }
    }

    /// Reads a `.workflow` bundle: `nil` unless it is a Quick Action or Service that accepts files
    /// or folders and is offered in every app or in Finder. The accepted types come from
    /// `NSSendFileTypes` of the bundle's `NSServices` entry, otherwise from the service input type
    /// in `document.wflow`.
    public static func workflow(at url: URL) -> AutomatorWorkflow? {
        let contents = url.appendingPathComponent("Contents", isDirectory: true)
        let info = propertyList(contents.appendingPathComponent("Info.plist"))
        let service = PreferenceValue.array(info?["NSServices"])?.first.flatMap(PreferenceValue.dictionary)
        let metadata = PreferenceValue.dictionary(propertyList(contents.appendingPathComponent("document.wflow"))?["workflowMetaData"])
        guard service != nil || metadata != nil else { return nil }

        if let type = PreferenceValue.string(metadata?["workflowTypeIdentifier"]), type != servicesWorkflowType { return nil }
        guard isOfferedToFinder(service: service, metadata: metadata) else { return nil }

        var accepted = PreferenceValue.array(service?["NSSendFileTypes"])?.compactMap(PreferenceValue.string) ?? []
        if accepted.isEmpty {
            let inputType = PreferenceValue.string(metadata?["serviceInputTypeIdentifier"])
                ?? PreferenceValue.string(metadata?["inputTypeIdentifier"])
            accepted = inputType.flatMap(acceptedContentTypes(forAutomatorInputType:)) ?? []
        }
        if accepted.isEmpty, let sendTypes = PreferenceValue.array(service?["NSSendTypes"])?.compactMap(PreferenceValue.string),
           sendTypes.contains(where: { fileSendTypes.contains($0) }) {
            accepted = [UTType.item.identifier]
        }
        guard !accepted.isEmpty else { return nil }

        let menuItem = PreferenceValue.dictionary(service?["NSMenuItem"])
        let declaredName = PreferenceValue.string(menuItem?["default"])?.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = declaredName.flatMap { $0.isEmpty ? nil : $0 } ?? url.deletingPathExtension().lastPathComponent
        let icon = PreferenceValue.string(service?["NSIconName"]) ?? PreferenceValue.string(metadata?["systemImageName"])
        return AutomatorWorkflow(url: url, name: name, acceptedContentTypes: accepted, iconName: icon)
    }

    /// The pasteboard types of services that receive files.
    static let fileSendTypes: Set<String> = ["NSFilenamesPboardType", "public.file-url", "NSURLPboardType"]

    /// Maps an Automator input type (`com.apple.Automator.fileSystemObject[.kind]`) to UTType
    /// identifiers; `nil` for inputs that are not files (text, URLs, no input).
    public static func acceptedContentTypes(forAutomatorInputType identifier: String) -> [String]? {
        let base = "com.apple.Automator.fileSystemObject"
        guard identifier.hasPrefix(base) else { return nil }
        let suffix = identifier.dropFirst(base.count)
        guard !suffix.isEmpty else { return [UTType.item.identifier] }
        guard suffix.hasPrefix(".") else { return nil }
        switch suffix.dropFirst().lowercased() {
        case "folder": return [UTType.folder.identifier]
        case "image": return [UTType.image.identifier]
        case "movie", "video": return [UTType.movie.identifier]
        case "audio", "sound", "music": return [UTType.audio.identifier]
        case "pdf": return [UTType.pdf.identifier]
        case "text", "document": return [UTType.text.identifier]
        case "application", "app": return [UTType.application.identifier]
        case "font": return [UTType.font.identifier]
        default: return [UTType.item.identifier]
        }
    }

    /// Whether a service is offered in every app or in Finder (`NSRequiredContext`, or the
    /// workflow's `serviceApplicationBundleID`).
    static func isOfferedToFinder(service: [String: Any]?, metadata: [String: Any]?) -> Bool {
        var required: [String] = []
        let contexts: [[String: Any]]
        switch service?["NSRequiredContext"] {
        case let dictionary as [String: Any]: contexts = [dictionary]
        case let array as [Any]: contexts = array.compactMap(PreferenceValue.dictionary)
        default: contexts = []
        }
        for context in contexts {
            switch context["NSApplicationIdentifier"] {
            case let identifier as String: required.append(identifier)
            case let identifiers as [Any]: required += identifiers.compactMap(PreferenceValue.string)
            default: break
            }
        }
        if required.isEmpty, let identifier = PreferenceValue.string(metadata?["serviceApplicationBundleID"]), !identifier.isEmpty {
            required = [identifier]
        }
        return required.isEmpty || required.contains { $0.caseInsensitiveCompare(finderBundleIdentifier) == .orderedSame }
    }

    private static func propertyList(_ url: URL) -> [String: Any]? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }
}
