import CryptoKit
import ExplorerCore
import Foundation
import MetricKit

/// Keeps the MetricKit reports the system delivers (MAC-G071): daily metrics and diagnostics
/// (crashes, hangs, CPU and disk-write exceptions) are written as JSON files to
/// `~/Library/Logs/MacExplorer/Diagnostics/`, where Collect Diagnostics… (MAC-G072) and the
/// launch's crash notice pick them up. The diagnostics of earlier runs
/// (`pastDiagnosticPayloads`) are read at launch. Nothing leaves the Mac; the newest ``limit``
/// files are kept.
final class MetricKitRecorder: NSObject, MXMetricManagerSubscriber {
    /// The most reports kept.
    nonisolated static let limit = 20
    /// The file name prefix of diagnostic payloads.
    nonisolated static let diagnosticsPrefix = "diagnostics-"
    /// The file name prefix of metric payloads.
    nonisolated static let metricsPrefix = "metrics-"

    /// The folder of the reports.
    nonisolated let directory: URL
    private var isSubscribed = false

    /// A recorder writing to `directory`.
    init(directory: URL) {
        self.directory = directory
    }

    /// Subscribes to MetricKit (the running app only).
    func start() {
        guard !isSubscribed else { return }
        isSubscribed = true
        MXMetricManager.shared.add(self)
    }

    /// Stores the diagnostics MetricKit kept from earlier runs (`pastDiagnosticPayloads`; read
    /// at launch, before the crash notice looks for them). Returns the files written.
    @discardableResult
    func storePastDiagnostics() async -> [URL] {
        let past = MXMetricManager.shared.pastDiagnosticPayloads.map { $0.jsonRepresentation() }
        let directory = directory
        return await Task.detached(priority: .utility) { Self.write(past, kind: "diagnostics", to: directory) }.value
    }

    /// Ends the subscription.
    func stop() {
        guard isSubscribed else { return }
        isSubscribed = false
        MXMetricManager.shared.remove(self)
    }

    nonisolated func didReceive(_ payloads: [MXMetricPayload]) {
        Self.write(payloads.map { $0.jsonRepresentation() }, kind: "metrics", to: directory)
    }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        Self.write(payloads.map { $0.jsonRepresentation() }, kind: "diagnostics", to: directory)
    }

    /// The content fingerprint in a report's file name (a payload delivered twice, for example
    /// again through `pastDiagnosticPayloads`, is stored once).
    nonisolated static func fingerprint(of report: Data) -> String {
        SHA256.hash(data: report).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// Writes reports (`<kind>-<seconds>-<fingerprint>.json`), skipping those already stored, and
    /// removes the oldest beyond ``limit``. Returns the files written.
    @discardableResult
    nonisolated static func write(_ reports: [Data], kind: String, to directory: URL, now: Date = Date()) -> [URL] {
        guard !reports.isEmpty else { return [] }
        let manager = FileManager.default
        var written: [URL] = []
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            let existing = Set(((try? manager.contentsOfDirectory(atPath: directory.path)) ?? []).compactMap { name -> String? in
                guard name.hasSuffix(".json") else { return nil }
                return name.dropLast(5).split(separator: "-").last.map(String.init)
            })
            let stamp = Int(now.timeIntervalSince1970)
            for report in reports {
                let fingerprint = fingerprint(of: report)
                guard !existing.contains(fingerprint) else { continue }
                let file = directory.appending(component: "\(kind)-\(stamp)-\(fingerprint).json") // posix-name: generated report name
                try report.write(to: file, options: .atomic)
                written.append(file)
            }
            let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
                .filter { $0.pathExtension == "json" && ($0.lastPathComponent.hasPrefix(diagnosticsPrefix) || $0.lastPathComponent.hasPrefix(metricsPrefix)) }
                .sorted { lhs, rhs in
                    let left = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    let right = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                    return left == right ? lhs.lastPathComponent > rhs.lastPathComponent : left > right
                }
            for file in files.dropFirst(limit) { try? manager.removeItem(at: file) }
            if !written.isEmpty { Log.app.notice("MetricKit delivered \(written.count, privacy: .public) new \(kind, privacy: .public) report(s)") }
        } catch {
            Log.app.error("Writing MetricKit reports failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        return written
    }
}
