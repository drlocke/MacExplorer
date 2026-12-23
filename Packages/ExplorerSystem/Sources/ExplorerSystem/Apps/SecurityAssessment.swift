import ExplorerCore
import Foundation
import Security
import UniformTypeIdentifiers

/// The result of `tools.checkSecurity` ("Check Security…", DEV-170) for one item: code
/// signature, notarization, the Gatekeeper verdict and the quarantine origin.
///
/// No malware scan is performed and nothing claims one: XProtect has no on-demand scan API.
public struct SecurityReport: Sendable, Hashable {
    /// The code signature of the item.
    public enum Signature: Sendable, Hashable {
        /// No signature at all ("This item isn’t signed.").
        case unsigned
        /// A signature exists but does not validate (modified after signing, broken seal).
        case invalid(reason: String)
        /// Signed locally without an identity (ad hoc).
        case adHoc(identifier: String?)
        /// Signed with a certificate; `signer` is the leaf certificate's summary
        /// ("Developer ID Application: Example Corp (TEAMID)", "Software Signing").
        case signed(signer: String, teamIdentifier: String?, identifier: String?, isApple: Bool)
    }

    /// The Gatekeeper assessment (`spctl --assess`).
    public enum GatekeeperVerdict: Sendable, Hashable {
        /// Accepted; `source` is spctl's source ("Notarized Developer ID", "Apple System").
        case accepted(source: String?)
        /// Rejected with spctl's reason ("no usable signature", "Unnotarized Developer ID").
        case rejected(reason: String)
        /// The assessment could not be made (tool failed or timed out).
        case notAssessed
    }

    /// The quarantine information of a downloaded item (DEV-169).
    public struct Origin: Sendable, Hashable {
        public var agentName: String?
        public var originURL: URL?
        public var dataURL: URL?
        public var date: Date?

        public init(agentName: String? = nil, originURL: URL? = nil, dataURL: URL? = nil, date: Date? = nil) {
            self.agentName = agentName
            self.originURL = originURL
            self.dataURL = dataURL
            self.date = date
        }
    }

    public var url: URL
    public var signature: Signature
    /// Whether a notarization ticket was found; `nil` when not applicable (Apple system code,
    /// unsigned items) or unknown.
    public var isNotarized: Bool?
    public var gatekeeper: GatekeeperVerdict
    public var origin: Origin?

    public init(url: URL, signature: Signature, isNotarized: Bool?, gatekeeper: GatekeeperVerdict, origin: Origin?) {
        self.url = url
        self.signature = signature
        self.isNotarized = isNotarized
        self.gatekeeper = gatekeeper
        self.origin = origin
    }

    /// The result sheet lines in the app language: "Signed by: …", "Notarized: Yes",
    /// "Gatekeeper: Accepted", the quarantine origin, or "This item isn’t signed.".
    public func summaryLines(locale: Locale = LocalizationOverride.formattingLocale, timeZone: TimeZone = .autoupdatingCurrent) -> [String] {
        var lines: [String] = []
        switch signature {
        case .unsigned:
            lines.append(loc("security.unsigned"))
        case .invalid(let reason):
            lines.append(loc("security.signatureInvalid \(reason)"))
        case .adHoc:
            lines.append(loc("security.adHoc"))
        case .signed(let signer, _, _, _):
            lines.append(loc("security.signedBy \(signer)"))
        }
        if let isNotarized {
            lines.append(isNotarized ? loc("security.notarized.yes") : loc("security.notarized.no"))
        }
        switch gatekeeper {
        case .accepted: lines.append(loc("security.gatekeeper.accepted"))
        case .rejected(let reason): lines.append(loc("security.gatekeeper.rejected \(reason)"))
        case .notAssessed: lines.append(loc("security.gatekeeper.notAssessed"))
        }
        if let origin {
            let source = origin.originURL ?? origin.dataURL
            let date = origin.date.map { DateFormatterStyle.short.string(from: $0, locale: locale, timeZone: timeZone) }
            switch (source, origin.agentName, date) {
            case let (source?, agent?, date?):
                lines.append(loc("security.origin.full \(Self.displayString(source)) \(agent) \(date)"))
            case let (source?, _, _):
                lines.append(loc("security.origin.source \(Self.displayString(source))"))
            default:
                lines.append(loc("security.origin.quarantined"))
            }
        }
        return lines
    }

    static func displayString(_ url: URL) -> String {
        url.isFileURL ? url.path : url.absoluteString
    }
}

/// The contents of the Signature tab of Properties (PANE-132) for an app bundle, a Mach-O
/// executable, an installer package or a disk image.
public struct CodeSignatureDetails: Sendable, Hashable {
    /// Whether the signature validates (`SecStaticCodeCheckValidity` with all architectures and
    /// strict validation; `pkgutil --check-signature` for installer packages).
    public enum Validity: Sendable, Hashable {
        /// "This signature is valid."
        case valid
        /// The signature does not validate; `reason` is the system's message.
        case invalid(reason: String)
        /// The item isn't signed.
        case unsigned
    }

    public var url: URL
    public var signature: SecurityReport.Signature
    public var validity: Validity
    /// The secure timestamp, otherwise the signing time the signer claims; `nil` without either
    /// (Apple system code has none).
    public var timestamp: Date?
    /// Whether ``timestamp`` comes from a trusted timestamp server.
    public var isTimestampTrusted: Bool
    /// The Hardened Runtime flag.
    public var isHardenedRuntime: Bool
    /// The certificate chain, leaf first, as subject summaries.
    public var certificateSummaries: [String]
    /// The DER data of the chain, leaf first, for the certificate sheet (empty for installer
    /// packages, whose chain `pkgutil` reports only as text).
    public var certificateData: [Data]
    /// Whether the item is notarized; `nil` when not applicable (Apple code, unsigned items).
    public var isNotarized: Bool?
    public var gatekeeper: SecurityReport.GatekeeperVerdict

    /// A value.
    public init(
        url: URL, signature: SecurityReport.Signature, validity: Validity, timestamp: Date? = nil, isTimestampTrusted: Bool = false,
        isHardenedRuntime: Bool = false, certificateSummaries: [String] = [], certificateData: [Data] = [], isNotarized: Bool? = nil,
        gatekeeper: SecurityReport.GatekeeperVerdict = .notAssessed
    ) {
        self.url = url
        self.signature = signature
        self.validity = validity
        self.timestamp = timestamp
        self.isTimestampTrusted = isTimestampTrusted
        self.isHardenedRuntime = isHardenedRuntime
        self.certificateSummaries = certificateSummaries
        self.certificateData = certificateData
        self.isNotarized = isNotarized
        self.gatekeeper = gatekeeper
    }

    /// The ad hoc flag (signed locally without an identity).
    public var isAdHoc: Bool {
        if case .adHoc = signature { return true }
        return false
    }

    /// The team identifier of a signed item.
    public var teamIdentifier: String? {
        if case .signed(_, let team, _, _) = signature { return team }
        return nil
    }

    /// The signing identifier ("com.apple.calculator").
    public var identifier: String? {
        switch signature {
        case .signed(_, _, let identifier, _): identifier
        case .adHoc(let identifier): identifier
        case .unsigned, .invalid: nil
        }
    }

    /// "This signature is valid.", the validation error, or "This item isn’t signed.".
    public var validityText: String {
        switch validity {
        case .valid: loc("security.signatureValid")
        case .invalid(let reason): loc("security.signatureInvalid \(reason)")
        case .unsigned: loc("security.unsigned")
        }
    }
}

/// Assesses code signatures and Gatekeeper status (DEV-170) with the Security framework and
/// `spctl --assess` through ``ProcessRunning``.
public final class SecurityAssessment: Sendable {
    private let processRunner: any ProcessRunning
    private let spctlURL: URL
    private let pkgutilURL: URL
    private let queue = IntegrationSupport.makeQueue("security")

    /// - Parameters:
    ///   - processRunner: runs `spctl` and `pkgutil`.
    ///   - spctlURL: the Gatekeeper tool.
    ///   - pkgutilURL: the installer package tool (`--check-signature`).
    public init(processRunner: any ProcessRunning = ProcessRunner(), spctlURL: URL = URL(fileURLWithPath: "/usr/sbin/spctl"),
                pkgutilURL: URL = URL(fileURLWithPath: "/usr/sbin/pkgutil")) {
        self.processRunner = processRunner
        self.spctlURL = spctlURL
        self.pkgutilURL = pkgutilURL
    }

    /// Assesses one item.
    public func assess(_ url: URL) async -> SecurityReport {
        let (signature, notarizedByRequirement) = await IntegrationSupport.run(on: queue) { Self.signature(of: url) }
        let gatekeeper = await gatekeeperVerdict(for: url)
        let isNotarized = Self.notarization(signature: signature, gatekeeper: gatekeeper, byRequirement: notarizedByRequirement)
        let origin = Self.quarantineOrigin(of: url)
        return SecurityReport(url: url, signature: signature, isNotarized: isNotarized, gatekeeper: gatekeeper, origin: origin)
    }

    /// Whether Properties shows the Signature tab (PANE-132): app bundles, Mach-O executables,
    /// installer packages and disk images. Never downloads a cloud-only file (DEV-067).
    public func showsSignatureTab(for url: URL) async -> Bool {
        (try? await IntegrationSupport.runWithoutMaterializing(on: queue) { Self.isSignableItem(url) }) ?? false
    }

    /// The Signature tab of an item: signer, team and signing identifier, timestamp, flags,
    /// validity, certificate chain, notarization and the Gatekeeper verdict (PANE-132).
    public func signatureDetails(of url: URL) async -> CodeSignatureDetails {
        if Self.isInstallerPackage(url) { return await packageSignatureDetails(of: url) }
        let (details, notarizedByRequirement) = await IntegrationSupport.run(on: queue) { Self.codeSignatureDetails(of: url) }
        var result = details
        result.gatekeeper = await gatekeeperVerdict(for: url)
        result.isNotarized = Self.notarization(signature: details.signature, gatekeeper: result.gatekeeper, byRequirement: notarizedByRequirement)
        return result
    }

    /// The signature of an installer package from `pkgutil --check-signature`.
    func packageSignatureDetails(of url: URL) async -> CodeSignatureDetails {
        let request = ProcessRequest(executable: pkgutilURL, arguments: ["--check-signature", url.path], timeout: .seconds(20))
        var details: CodeSignatureDetails
        if let result = try? await processRunner.run(request) {
            details = Self.parsePkgutil(result, url: url)
        } else {
            details = CodeSignatureDetails(url: url, signature: .unsigned, validity: .unsigned)
            Log.system.error("pkgutil --check-signature did not run for \(url.path, privacy: .private)")
        }
        details.gatekeeper = await gatekeeperVerdict(for: url)
        return details
    }

    /// Notarization: `nil` for Apple code and unsigned items, `true` when Gatekeeper's source
    /// says notarized or the `notarized` requirement holds, otherwise `false`.
    static func notarization(signature: SecurityReport.Signature, gatekeeper: SecurityReport.GatekeeperVerdict, byRequirement: Bool?) -> Bool? {
        switch signature {
        case .signed(_, _, _, let isApple):
            if isApple { return nil }
            if case .accepted(let source?) = gatekeeper, source.localizedCaseInsensitiveContains("notarized"),
               !source.localizedCaseInsensitiveContains("unnotarized") {
                return true
            }
            return byRequirement
        case .adHoc, .invalid:
            return false
        case .unsigned:
            return nil
        }
    }

    /// The Gatekeeper verdict: `spctl --assess --type execute` for apps and executables,
    /// `--type install` for installer packages, `--type open --context context:primary-signature`
    /// for documents.
    public func gatekeeperVerdict(for url: URL) async -> SecurityReport.GatekeeperVerdict {
        let request = ProcessRequest(executable: spctlURL, arguments: Self.spctlArguments(for: url), timeout: .seconds(15))
        guard let result = try? await processRunner.run(request) else { return .notAssessed }
        return Self.parseSpctl(result)
    }

    // MARK: - Helpers

    static func spctlArguments(for url: URL) -> [String] {
        let pathExtension = url.pathExtension.lowercased()
        if ["pkg", "mpkg"].contains(pathExtension) {
            return ["--assess", "--type", "install", "-vv", url.path]
        }
        let isBundle = ["app", "bundle", "framework", "plugin", "appex", "kext", "xpc"].contains(pathExtension)
        if isBundle || FileManager.default.isExecutableFile(atPath: url.path) && !Self.isDirectory(url) {
            return ["--assess", "--type", "execute", "-vv", url.path]
        }
        return ["--assess", "--type", "open", "--context", "context:primary-signature", "-vv", url.path]
    }

    /// Parses spctl's report (`<path>: accepted` / `rejected`, `source=…`, `origin=…`).
    static func parseSpctl(_ result: ProcessResult) -> SecurityReport.GatekeeperVerdict {
        let text = result.standardErrorText + "\n" + result.standardOutputText
        let source = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("source=") }
            .map { String($0.dropFirst("source=".count)) }
        switch result.exitStatus {
        case 0 where !result.wasTerminatedBySignal:
            return .accepted(source: source)
        case 3:
            return .rejected(reason: source ?? text.trimmingCharacters(in: .whitespacesAndNewlines))
        default:
            if text.contains(": rejected") { return .rejected(reason: source ?? "") }
            return .notAssessed
        }
    }

    /// The signature (Security framework) and whether the `notarized` requirement holds.
    static func signature(of url: URL) -> (SecurityReport.Signature, Bool?) {
        let (details, notarized) = inspect(url, validation: SecCSFlags(rawValue: kSecCSCheckAllArchitectures))
        return (details.signature, notarized)
    }

    /// The Signature tab details (without Gatekeeper and notarization), validated strictly.
    static func codeSignatureDetails(of url: URL) -> (CodeSignatureDetails, Bool?) {
        inspect(url, validation: SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate))
    }

    /// Reads and validates the code signature of an item with the Security framework.
    private static func inspect(_ url: URL, validation: SecCSFlags) -> (CodeSignatureDetails, Bool?) {
        let unsigned = CodeSignatureDetails(url: url, signature: .unsigned, validity: .unsigned)
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess, let code = staticCode else {
            return (unsigned, nil)
        }
        let validity = SecStaticCodeCheckValidity(code, validation, nil)
        if validity == errSecCSUnsigned { return (unsigned, nil) }

        var information: CFDictionary?
        _ = SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
        let info = information as? [String: Any] ?? [:]
        let identifier = info[kSecCodeInfoIdentifier as String] as? String
        let flags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
        let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
        let secureTimestamp = info[kSecCodeInfoTimestamp as String] as? Date
        var details = CodeSignatureDetails(
            url: url, signature: .unsigned, validity: .valid,
            timestamp: secureTimestamp ?? info[kSecCodeInfoTime as String] as? Date,
            isTimestampTrusted: secureTimestamp != nil,
            isHardenedRuntime: flags & SecCodeSignatureFlags.runtime.rawValue != 0,
            certificateSummaries: certificates.map { (SecCertificateCopySubjectSummary($0) as String?) ?? "" },
            certificateData: certificates.map { SecCertificateCopyData($0) as Data }
        )
        if validity != errSecSuccess {
            let message = (SecCopyErrorMessageString(validity, nil) as String?) ?? "OSStatus \(validity)"
            details.signature = .invalid(reason: message)
            details.validity = .invalid(reason: message)
            return (details, false)
        }
        if flags & SecCodeSignatureFlags.adhoc.rawValue != 0 || certificates.isEmpty {
            details.signature = .adHoc(identifier: identifier)
            return (details, false)
        }
        let signer = details.certificateSummaries.first.flatMap { $0.isEmpty ? nil : $0 } ?? identifier ?? ""
        let isApple = requirement("anchor apple", holdsFor: code)
        let notarized = isApple ? nil : requirement("notarized", holdsFor: code)
        let team = info[kSecCodeInfoTeamIdentifier as String] as? String
        details.signature = .signed(signer: signer, teamIdentifier: team, identifier: identifier, isApple: isApple)
        return (details, notarized)
    }

    /// Parses `pkgutil --check-signature` (status, notarization, timestamp, certificate chain).
    static func parsePkgutil(_ result: ProcessResult, url: URL) -> CodeSignatureDetails {
        let lines = result.standardOutputText.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        func value(after prefix: String) -> String? {
            lines.first { $0.hasPrefix(prefix) }.map { $0.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces) }
        }
        let status = value(after: "Status:") ?? ""
        guard !status.isEmpty, !status.localizedCaseInsensitiveContains("no signature") else {
            return CodeSignatureDetails(url: url, signature: .unsigned, validity: .unsigned)
        }
        var chain: [String] = []
        var inChain = false
        for line in lines {
            if line.hasPrefix("Certificate Chain:") { inChain = true; continue }
            guard inChain, let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty else { continue }
            let subject = line[line.index(after: dot)...].trimmingCharacters(in: .whitespaces)
            if !subject.isEmpty { chain.append(subject) }
        }
        var timestamp: Date?
        var trusted = false
        if let line = lines.first(where: { $0.hasPrefix("Signed with") && $0.contains("timestamp") }),
           let range = line.range(of: "on:") {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd HH:mm:ss Z"
            timestamp = formatter.date(from: line[range.upperBound...].trimmingCharacters(in: .whitespaces))
            trusted = !line.localizedCaseInsensitiveContains("untrusted")
        }
        let isApple = status.localizedCaseInsensitiveContains("Apple Software") || status.localizedCaseInsensitiveContains("trusted by macOS")
            || status.localizedCaseInsensitiveContains("trusted by Mac OS X")
        let problems = ["untrusted", "revoked", "expired", "invalid", "failed"]
        if !result.succeeded || problems.contains(where: { status.localizedCaseInsensitiveContains($0) }) {
            return CodeSignatureDetails(url: url, signature: .invalid(reason: status), validity: .invalid(reason: status),
                                        timestamp: timestamp, isTimestampTrusted: trusted, certificateSummaries: chain, isNotarized: false)
        }
        let notarization = value(after: "Notarization:")
        let isNotarized: Bool? = isApple ? nil : notarization?.localizedCaseInsensitiveContains("trusted by the Apple notary service") == true
        let signer = chain.first ?? status
        return CodeSignatureDetails(
            url: url, signature: .signed(signer: signer, teamIdentifier: teamIdentifier(inSubject: signer), identifier: nil, isApple: isApple),
            validity: .valid, timestamp: timestamp, isTimestampTrusted: trusted, certificateSummaries: chain, isNotarized: isNotarized
        )
    }

    /// The team identifier at the end of a Developer ID subject ("… (ABCDE12345)").
    static func teamIdentifier(inSubject subject: String) -> String? {
        guard subject.hasSuffix(")"), let open = subject.lastIndex(of: "(") else { return nil }
        let team = subject[subject.index(after: open) ..< subject.index(before: subject.endIndex)]
        guard team.count == 10, team.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { return nil }
        return String(team)
    }

    // MARK: - Signature tab items

    static func isInstallerPackage(_ url: URL) -> Bool {
        ["pkg", "mpkg"].contains(url.pathExtension.lowercased())
    }

    /// App bundles, Mach-O executables (by their magic number), installer packages and disk images.
    static func isSignableItem(_ url: URL) -> Bool {
        if isInstallerPackage(url) { return FileManager.default.fileExists(atPath: url.path) }
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .contentTypeKey])
        if values?.isDirectory == true {
            return url.pathExtension.lowercased() == "app" || values?.contentType?.conforms(to: .applicationBundle) == true
        }
        guard values?.isRegularFile == true else { return false }
        if url.pathExtension.lowercased() == "dmg" { return true }
        return isMachO(url)
    }

    /// Whether a file starts with a Mach-O or universal ("fat") header. `0xCAFEBABE` is also the
    /// Java class file magic; like `file(1)`, an architecture count above 30 means Java.
    static func isMachO(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 8), header.count >= 4 else { return false }
        let bytes = [UInt8](header)
        let magic = bytes[0 ..< 4].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        switch magic {
        case 0xFEEDFACE, 0xFEEDFACF, 0xCEFAEDFE, 0xCFFAEDFE:
            return true
        case 0xCAFEBABE, 0xCAFEBABF:
            guard bytes.count >= 8 else { return false }
            let count = bytes[4 ..< 8].reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            return count > 0 && count <= 30
        case 0xBEBAFECA, 0xBFBAFECA:
            return true
        default:
            return false
        }
    }

    static func requirement(_ text: String, holdsFor code: SecStaticCode) -> Bool {
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess, let requirement else { return false }
        return SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    /// The quarantine properties of an item (DEV-169), `nil` when it is not quarantined.
    static func quarantineOrigin(of url: URL) -> SecurityReport.Origin? {
        guard let properties = (try? url.resourceValues(forKeys: [.quarantinePropertiesKey]))?.quarantineProperties else { return nil }
        func urlValue(_ key: String) -> URL? {
            if let value = properties[key] as? URL { return value }
            return (properties[key] as? String).flatMap(URL.init(string:))
        }
        return SecurityReport.Origin(
            agentName: properties["LSQuarantineAgentName"] as? String,
            originURL: urlValue("LSQuarantineOriginURL"),
            dataURL: urlValue("LSQuarantineDataURL"),
            date: properties["LSQuarantineTimeStamp"] as? Date
        )
    }

    static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true
    }
}
