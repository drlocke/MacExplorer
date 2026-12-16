import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import Foundation
import OSLog

/// What Collect Diagnostics… includes (MAC-G072).
struct DiagnosticsOptions: Hashable {
    /// App version and build, macOS version, hardware model, language, window and tab counts.
    var includesSystemInfo = true
    /// The changed settings, redacted.
    var includesSettings = true
    /// The last five crash reports of MacExplorer.
    var includesCrashReports = true
    /// The MetricKit diagnostics collected locally (MAC-G071).
    var includesMetricKit = true
    /// MacExplorer's log messages of the last 24 hours.
    var includesLogs = true
    /// "Include file and folder names": paths and server names stay in the settings export and
    /// the open tabs' folders are listed (default off). Log messages stay redacted either way.
    var includesNames = false
}

/// Collects the diagnostics bundle of Help ▸ Collect Diagnostics… (MAC-G072): a staging folder
/// with `info.txt`, `settings.json`, `CrashReports/`, `MetricKit/` and `macexplorer.log`, zipped
/// with `ditto -c -k --sequesterRsrc` to "MacExplorer Diagnostics <yyyy-MM-dd HH.mm>.zip" in the
/// destination (the Desktop). Nothing leaves the Mac. Without "Include file and folder names"
/// every path and server name is removed from the settings, and the home folder is written as
/// `~` in every text of the bundle.
final class DiagnosticsCollector {
    /// Reads MacExplorer's log messages (tests inject a fixed text).
    typealias LogReader = @Sendable (_ since: Date) async -> String

    /// The most crash reports included.
    static let crashReportLimit = 5
    /// The log period.
    static let logPeriod: TimeInterval = 24 * 3600

    private weak var app: AppModel?
    /// The model the collector reads (revealing the ZIP, alerts).
    var appModel: AppModel? { app }
    /// Where the ZIP is written.
    let destination: URL
    /// Where the system writes MacExplorer's crash reports.
    let crashReportsDirectory: URL
    /// Where MetricKit payloads are kept (MAC-G071).
    let metricKitDirectory: URL
    /// The home folder that is written as `~`.
    let homeDirectory: URL
    private let processRunner: any ProcessRunning
    private let readLog: LogReader
    private let now: () -> Date

    /// - Parameters:
    ///   - app: the model (settings, windows).
    ///   - destination: the folder of the ZIP.
    ///   - crashReportsDirectory: `~/Library/Logs/DiagnosticReports`.
    ///   - metricKitDirectory: `<Application Support>/MacExplorer/Diagnostics/MetricKit`.
    ///   - homeDirectory: the user's home folder.
    ///   - processRunner: runs `ditto` (and `log` in production).
    ///   - readLog: the log reader (`nil` = ``systemLog(runner:)``).
    ///   - now: the clock of the archive name.
    init(app: AppModel, destination: URL, crashReportsDirectory: URL, metricKitDirectory: URL, homeDirectory: URL,
         processRunner: any ProcessRunning = ProcessRunner(), readLog: LogReader? = nil, now: @escaping () -> Date = Date.init) {
        self.app = app
        self.destination = destination
        self.crashReportsDirectory = crashReportsDirectory
        self.metricKitDirectory = metricKitDirectory
        self.homeDirectory = homeDirectory
        self.processRunner = processRunner
        self.readLog = readLog ?? Self.systemLog(runner: processRunner)
        self.now = now
    }

    /// The collector of an environment: the configured destination, the user's crash reports.
    convenience init(environment: AppEnvironment) {
        self.init(app: environment.app, destination: environment.configuration.diagnosticsDestination,
                  crashReportsDirectory: environment.configuration.resolvedCrashReportsDirectory,
                  metricKitDirectory: AppEnvironment.metricKitDirectory(in: environment.configuration),
                  homeDirectory: URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true))
    }

    // MARK: Naming

    /// "MacExplorer Diagnostics 2026-09-30 17.05.zip" / „MacExplorer-Diagnosedaten 2026-09-30 17.05.zip“.
    static func archiveName(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH.mm" // lint:allow file-name timestamp specified by MAC-G072
        return loc("diagnostics.archiveName \(formatter.string(from: date))") + ".zip" // lint:allow file name: localized base name, then the extension (MAC-G072)
    }

    // MARK: Collecting

    /// Collects the bundle and returns the ZIP.
    func collect(_ options: DiagnosticsOptions) async throws(ExplorerError) -> URL {
        let manager = FileManager.default
        let staging = manager.temporaryDirectory.appending(components: "MacExplorer", "Diagnostics-\(UUID().uuidString)", directoryHint: .isDirectory) // posix-name: generated staging name
        let date = now()
        let name = Self.archiveName(for: date)
        let folder = staging.appending(component: (name as NSString).deletingPathExtension, directoryHint: .isDirectory) // posix-name: generated archive name
        defer { try? manager.removeItem(at: staging) }
        do {
            try manager.createDirectory(at: folder, withIntermediateDirectories: true)
            if options.includesSystemInfo { try write(systemInfo(options: options, date: date), to: folder.appending(component: "info.txt"), options: options) }
            if options.includesSettings { try settingsExport(options: options).write(to: folder.appending(component: "settings.json")) }
            if options.includesCrashReports { try copyCrashReports(into: folder.appending(component: "CrashReports", directoryHint: .isDirectory), options: options) }
            if options.includesMetricKit { try copyMetricKit(into: folder.appending(component: "MetricKit", directoryHint: .isDirectory), options: options) }
            if options.includesLogs {
                let log = await readLog(date.addingTimeInterval(-Self.logPeriod))
                try write(log, to: folder.appending(component: "macexplorer.log"), options: options)
            }
            try manager.createDirectory(at: destination, withIntermediateDirectories: true)
        } catch {
            throw ExplorerError(error, url: folder)
        }
        let archive = uniqueURL(for: name)
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/ditto"),
                                     arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, archive.path], timeout: .seconds(120))
        do {
            _ = try await processRunner.run(request).checked(tool: "ditto")
        } catch {
            throw ExplorerError(error, url: archive)
        }
        Log.app.notice("Diagnostics bundle written")
        return archive
    }

    /// The archive URL in the destination; a second bundle in the same minute gets " 2".
    private func uniqueURL(for name: String) -> URL {
        let stem = (name as NSString).deletingPathExtension
        var candidate = destination.appending(component: name) // posix-name: generated archive name
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = destination.appending(component: "\(stem) \(number).zip") // posix-name: generated archive name
            number += 1
        }
        return candidate
    }

    /// Writes a text, with the home folder as `~` unless names are included.
    private func write(_ text: String, to url: URL, options: DiagnosticsOptions) throws {
        try Data(redactingHome(text, options: options).utf8).write(to: url)
    }

    private func redactingHome(_ text: String, options: DiagnosticsOptions) -> String {
        guard !options.includesNames else { return text }
        var result = text
        for home in Set([homeDirectory.path, homeDirectory.resolvingSymlinksInPath().path]) where home.count > 1 {
            result = result.replacingOccurrences(of: home, with: "~")
        }
        let user = NSUserName()
        if user.count > 2 { result = result.replacingOccurrences(of: "/Users/\(user)", with: "~") }
        return result
    }

    /// Version, build, macOS, hardware model, language, windows and tabs (with their folders only
    /// when names are included).
    func systemInfo(options: DiagnosticsOptions, date: Date) -> String {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        let formatter = ISO8601DateFormatter()
        var lines = [
            "MacExplorer \(version) (\(build))",
            "Created: \(formatter.string(from: date))",
            "macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Hardware: \(Self.hardwareModel())",
            "Architecture: \(Self.architecture)",
            "Language: \(LocalizationOverride.effectiveLanguage ?? Bundle.main.preferredLocalizations.first ?? "en")",
        ]
        if let app {
            lines.append("Windows: \(app.windows.count), tabs: \(app.allTabs.count)")
            lines.append("Running operations: \(app.operations.activeJobs.count)")
            if options.includesNames {
                lines.append("")
                lines.append("Open tabs:")
                for window in app.windows {
                    for tab in window.tabs {
                        lines.append("- " + (tab.location.folderURL?.path(percentEncoded: false) ?? String(describing: tab.location)))
                    }
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The changed settings as JSON; without names every path, URL and server name is replaced.
    func settingsExport(options: DiagnosticsOptions) -> Data {
        let values = app?.stores.settings.exportableValues ?? [:]
        let redacted = options.includesNames ? values : values.mapValues(Self.redacted)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(redacted)) ?? Data("{}".utf8)
    }

    /// A value without paths, URLs and server names.
    nonisolated static func redacted(_ value: SettingValue) -> SettingValue {
        switch value {
        case .string(let text):
            return containsName(text) ? .string("<redacted>") : value
        case .array(let values):
            return .array(values.map(redacted))
        case .object(let fields):
            if fields["data"] != nil || fields["path"] != nil { return .string("<redacted>") }
            return .object(fields.mapValues(redacted))
        default:
            return value
        }
    }

    /// Whether a text looks like a path, a URL, a server or an address.
    nonisolated static func containsName(_ text: String) -> Bool {
        text.contains("/") || text.contains("\\") || text.contains("@") || text.hasPrefix("~") || text.contains("://")
            || text.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$"#, options: .regularExpression) != nil
    }

    /// The newest MacExplorer crash reports (`MacExplorer*.ips`).
    private func copyCrashReports(into folder: URL, options: DiagnosticsOptions) throws {
        let reports = Self.newestFiles(in: crashReportsDirectory, limit: Self.crashReportLimit) {
            $0.lastPathComponent.hasPrefix("MacExplorer") && $0.pathExtension == "ips"
        }
        guard !reports.isEmpty else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for report in reports {
            let text = (try? String(contentsOf: report, encoding: .utf8)) ?? ""
            try write(text, to: folder.appending(component: report.lastPathComponent), options: options) // posix-name: lastPathComponent of a report file
        }
    }

    /// The MetricKit payloads (JSON files).
    private func copyMetricKit(into folder: URL, options: DiagnosticsOptions) throws {
        let payloads = Self.newestFiles(in: metricKitDirectory, limit: 50) { $0.pathExtension == "json" }
        guard !payloads.isEmpty else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for payload in payloads {
            let text = (try? String(contentsOf: payload, encoding: .utf8)) ?? ""
            try write(text, to: folder.appending(component: payload.lastPathComponent), options: options) // posix-name: lastPathComponent of a payload file
        }
    }

    /// The newest files of a folder that satisfy `include`.
    static func newestFiles(in folder: URL, limit: Int, include: (URL) -> Bool) -> [URL] {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .isRegularFileKey]
        guard let contents = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            return []
        }
        let files = contents.filter(include).compactMap { url -> (URL, Date)? in
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { return nil }
            return (url, values.contentModificationDate ?? .distantPast)
        }
        return files.sorted { $0.1 > $1.1 }.prefix(limit).map(\.0)
    }

    // MARK: System facts

    /// `hw.model` ("Mac16,10").
    static func hardwareModel() -> String {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return "?" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 else { return "?" }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static var architecture: String {
        #if arch(arm64)
        "arm64"
        #else
        "x86_64"
        #endif
    }

    /// Whether the user is an administrator (member of group `admin`, gid 80).
    nonisolated static func isAdministrator() -> Bool {
        var count: Int32 = 64
        var groups = [Int32](repeating: 0, count: Int(count))
        let user = getpwuid(getuid()).flatMap { $0.pointee.pw_name }
        guard let user, getgrouplist(user, Int32(getgid()), &groups, &count) != -1 else { return false }
        return groups.prefix(Int(count)).contains(80)
    }

    /// The production log reader: `log show` for the subsystem over the period (administrators),
    /// else the running process's messages from `OSLogStore`.
    nonisolated static func systemLog(runner: any ProcessRunning) -> LogReader {
        { since in
            if isAdministrator() {
                let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/log"),
                                             arguments: ["show", "--predicate", "subsystem == \"\(Log.subsystem)\"", "--last", "24h", "--style", "ndjson"],
                                             timeout: .seconds(90))
                if let result = try? await runner.run(request), result.succeeded { return result.standardOutputText }
            }
            return currentProcessLog(since: since)
        }
    }

    /// The running process's messages of the subsystem since a date (non-administrators).
    nonisolated static func currentProcessLog(since: Date) -> String {
        guard let store = try? OSLogStore(scope: .currentProcessIdentifier) else { return "" }
        let position = store.position(date: since)
        let predicate = NSPredicate(format: "subsystem == %@", Log.subsystem)
        guard let entries = try? store.getEntries(at: position, matching: predicate) else { return "" }
        let formatter = ISO8601DateFormatter()
        var lines: [String] = []
        for case let entry as OSLogEntryLog in entries {
            lines.append("\(formatter.string(from: entry.date)) [\(entry.category)] \(entry.composedMessage)")
        }
        return lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")
    }
}
