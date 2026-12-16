import ExplorerCore
import ExplorerTestSupport
import Foundation
import Security
import Testing
@testable import ExplorerSystem

@Suite(.timeLimit(.minutes(3)))
struct SecurityAssessmentTests {
    static let spctlAccepted = ProcessScript.Response(status: 0, error: "/Applications/Tool.app: accepted\nsource=Notarized Developer ID\norigin=Developer ID Application: Example Corp (ABCDE12345)\n")
    static let spctlRejected = ProcessScript.Response(status: 3, error: "/tmp/tool: rejected\nsource=no usable signature\n")

    @Test func unsignedItemsSayTheyAreNotSigned() async throws {
        let directory = try TemporaryDirectory()
        let script = try directory.createFile("tool.sh", contents: "#!/bin/sh\necho hi\n")
        try directory.setPermissions("tool.sh", 0o755)
        let assessment = SecurityAssessment(processRunner: ProcessScript { _ in Self.spctlRejected })
        let report = await assessment.assess(script)
        #expect(report.signature == .unsigned)
        #expect(report.isNotarized == nil)
        #expect(report.gatekeeper == .rejected(reason: "no usable signature"))
        LocalizationOverride.withLanguage("en") {
            #expect(report.summaryLines(locale: Locale(identifier: "en_US")).first == "This item isn’t signed.")
            #expect(report.summaryLines().contains("Gatekeeper: Rejected (no usable signature)"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(report.summaryLines().first == "Dieses Objekt ist nicht signiert.")
        }
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: "/bin/ls")))
    func appleBinariesAreSignedByApple() async throws {
        let assessment = SecurityAssessment(processRunner: ProcessScript { _ in .init(status: 0, error: "/bin/ls: accepted\nsource=Apple System\n") })
        let report = await assessment.assess(URL(fileURLWithPath: "/bin/ls"))
        guard case .signed(let signer, _, let identifier, let isApple) = report.signature else {
            Issue.record("expected a signature, got \(report.signature)")
            return
        }
        #expect(isApple)
        #expect(!signer.isEmpty)
        #expect(identifier == "com.apple.ls")
        #expect(report.isNotarized == nil, "notarization does not apply to Apple system code")
        #expect(report.gatekeeper == .accepted(source: "Apple System"))
        LocalizationOverride.withLanguage("en") {
            #expect(report.summaryLines().contains { $0.hasPrefix("Signed by: ") })
            #expect(report.summaryLines().contains("Gatekeeper: Accepted"))
        }
    }

    @Test func spctlOutputIsParsed() {
        #expect(SecurityAssessment.parseSpctl(ProcessResult(exitStatus: 0, standardError: Data(Self.spctlAccepted.error.utf8)))
            == .accepted(source: "Notarized Developer ID"))
        #expect(SecurityAssessment.parseSpctl(ProcessResult(exitStatus: 3, standardError: Data("x: rejected\nsource=Unnotarized Developer ID\n".utf8)))
            == .rejected(reason: "Unnotarized Developer ID"))
        #expect(SecurityAssessment.parseSpctl(ProcessResult(exitStatus: 1, standardError: Data("x: rejected\n".utf8))) == .rejected(reason: ""))
        #expect(SecurityAssessment.parseSpctl(ProcessResult(exitStatus: 2, standardError: Data("error".utf8))) == .notAssessed)
    }

    @Test func assessmentTypesFollowTheItemKind() throws {
        let directory = try TemporaryDirectory()
        let app = try directory.createFolder("Tool.app")
        let document = try directory.createFile("letter.pdf", contents: "%PDF")
        #expect(SecurityAssessment.spctlArguments(for: app).prefix(3) == ["--assess", "--type", "execute"])
        #expect(SecurityAssessment.spctlArguments(for: directory.url("Setup.pkg")).prefix(3) == ["--assess", "--type", "install"])
        #expect(SecurityAssessment.spctlArguments(for: document).contains("context:primary-signature"))
    }

    @Test func aFailingToolMeansNotAssessed() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("a.txt", contents: "x")
        let runner = ProcessScript { _ in .init(thrown: ExplorerError(.timeout)) }
        #expect(await SecurityAssessment(processRunner: runner).gatekeeperVerdict(for: file) == .notAssessed)
        LocalizationOverride.withLanguage("de") {
            let report = SecurityReport(url: file, signature: .adHoc(identifier: nil), isNotarized: false, gatekeeper: .notAssessed, origin: nil)
            #expect(report.summaryLines() == ["Dieses Objekt ist lokal ohne Entwickleridentität signiert.", "Notarisiert: Nein", "Gatekeeper: Nicht bewertet"])
        }
    }

    @Test func notarizationFromTheGatekeeperSource() {
        let signed = SecurityReport.Signature.signed(signer: "Developer ID Application: Example Corp (ABCDE12345)", teamIdentifier: "ABCDE12345",
                                                     identifier: "com.example.tool", isApple: false)
        let report = SecurityReport(url: URL(fileURLWithPath: "/Applications/Tool.app"), signature: signed, isNotarized: true,
                                    gatekeeper: .accepted(source: "Notarized Developer ID"), origin: nil)
        LocalizationOverride.withLanguage("en") {
            #expect(report.summaryLines() == ["Signed by: Developer ID Application: Example Corp (ABCDE12345)", "Notarized: Yes", "Gatekeeper: Accepted"])
        }
        LocalizationOverride.withLanguage("de") {
            #expect(report.summaryLines() == ["Signiert von: Developer ID Application: Example Corp (ABCDE12345)", "Notarisiert: Ja", "Gatekeeper: Zugelassen"])
        }
    }

    @Test func quarantineOriginIsShown() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("download.zip", contents: "x")
        // The xattr only (no Launch Services quarantine event is created for the test).
        let value = "0083;66f2a3c0;Safari;"
        let status = setxattr(file.path, "com.apple.quarantine", value, value.utf8.count, 0, 0)
        #expect(status == 0)
        let origin = try #require(SecurityAssessment.quarantineOrigin(of: file))
        #expect(origin.agentName == "Safari")
        #expect(origin.date != nil)
        let plain = SecurityReport(url: file, signature: .unsigned, isNotarized: nil, gatekeeper: .notAssessed, origin: origin)
        LocalizationOverride.withLanguage("en") { #expect(plain.summaryLines().last?.hasPrefix("This file came from another computer") == true) }

        let downloaded = SecurityReport.Origin(agentName: "Safari", dataURL: URL(string: "https://example.com/download.zip"),
                                               date: Date(timeIntervalSince1970: 1_790_236_920))
        let report = SecurityReport(url: file, signature: .unsigned, isNotarized: nil, gatekeeper: .notAssessed, origin: downloaded)
        let berlin = TimeZone(identifier: "Europe/Berlin") ?? .current
        LocalizationOverride.withLanguage("en") {
            #expect(report.summaryLines(locale: Locale(identifier: "en_US"), timeZone: berlin).last?
                .hasPrefix("Downloaded from: https://example.com/download.zip by Safari on 9/24/2026 10:02") == true)
        }
        LocalizationOverride.withLanguage("de") {
            #expect(report.summaryLines(locale: Locale(identifier: "de_DE"), timeZone: berlin).last
                == "Geladen von: https://example.com/download.zip mit Safari am 24.09.2026 10:02")
        }
        let sourceOnly = SecurityReport(url: file, signature: .unsigned, isNotarized: nil, gatekeeper: .notAssessed,
                                        origin: SecurityReport.Origin(originURL: URL(string: "https://example.com")))
        LocalizationOverride.withLanguage("de") { #expect(sourceOnly.summaryLines().last == "Geladen von: https://example.com") }
        let clean = try directory.createFile("clean.txt", contents: "x")
        #expect(SecurityAssessment.quarantineOrigin(of: clean) == nil)
    }

    // MARK: - Signature tab (PANE-132)

    static let calculator = URL(fileURLWithPath: "/System/Applications/Calculator.app")
    static let canSign = FileManager.default.isExecutableFile(atPath: "/usr/bin/codesign") && FileManager.default.fileExists(atPath: "/bin/ls")

    static let developerPackage = """
    Package "Setup.pkg":
       Status: signed by a developer certificate issued by Apple for distribution
       Notarization: trusted by the Apple notary service
       Signed with a trusted timestamp on: 2023-06-01 10:00:00 +0000
       Certificate Chain:
        1. Developer ID Installer: Example Corp (ABCDE12345)
           Expires: 2027-02-01 22:12:15 +0000
           SHA256 Fingerprint:
               12 34 56 78
           ------------------------------------------------------------------------
        2. Developer ID Certification Authority
           Expires: 2031-09-17 00:00:00 +0000
        3. Apple Root CA
           Expires: 2035-02-09 21:40:36 +0000

    """

    @Test func theSignatureTabIsShownForCodeInstallersAndDiskImages() async throws {
        let directory = try TemporaryDirectory()
        let assessment = SecurityAssessment(processRunner: ProcessScript())
        let text = try directory.createFile("notes.txt", contents: "text")
        let folder = try directory.createFolder("Folder")
        let package = try directory.createFile("Setup.pkg", contents: "xar!")
        let image = try directory.createFile("Disk.dmg", contents: "koly")
        let thin = try directory.createFile("thin", data: Data([0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0x00, 0x00, 0x01]))
        let fat = try directory.createFile("fat", data: Data([0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x02]))
        let java = try directory.createFile("Main.class", data: Data([0xCA, 0xFE, 0xBA, 0xBE, 0x00, 0x00, 0x00, 0x34]))
        let short = try directory.createFile("short", data: Data([0xCF, 0xFA]))
        #expect(!(await assessment.showsSignatureTab(for: text)))
        #expect(!(await assessment.showsSignatureTab(for: folder)))
        #expect(await assessment.showsSignatureTab(for: package))
        #expect(await assessment.showsSignatureTab(for: image))
        #expect(await assessment.showsSignatureTab(for: thin))
        #expect(await assessment.showsSignatureTab(for: fat))
        #expect(!(await assessment.showsSignatureTab(for: java)))
        #expect(!(await assessment.showsSignatureTab(for: short)))
        #expect(!(await assessment.showsSignatureTab(for: directory.url("missing.pkg"))))
        if FileManager.default.fileExists(atPath: Self.calculator.path) {
            #expect(await assessment.showsSignatureTab(for: Self.calculator))
        }
        if FileManager.default.fileExists(atPath: "/bin/ls") {
            #expect(await assessment.showsSignatureTab(for: URL(fileURLWithPath: "/bin/ls")))
        }
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: SecurityAssessmentTests.calculator.path)))
    func appleAppsHaveAValidSignatureWithTheirChain() async throws {
        let assessment = SecurityAssessment(processRunner: ProcessScript { _ in .init(status: 0, error: "accepted\nsource=Apple System\n") })
        let details = await assessment.signatureDetails(of: Self.calculator)
        guard case .signed(let signer, _, _, let isApple) = details.signature else {
            Issue.record("expected a signature, got \(details.signature)")
            return
        }
        #expect(isApple)
        #expect(!signer.isEmpty)
        #expect(details.identifier == "com.apple.calculator")
        #expect(details.validity == .valid)
        #expect(!details.isAdHoc)
        #expect(!details.certificateSummaries.isEmpty)
        #expect(details.certificateData.count == details.certificateSummaries.count)
        #expect(details.certificateData.allSatisfy { SecCertificateCreateWithData(nil, $0 as CFData) != nil })
        #expect(details.isNotarized == nil)
        #expect(details.gatekeeper == .accepted(source: "Apple System"))
        LocalizationOverride.withLanguage("en") { #expect(details.validityText == "This signature is valid.") }
        LocalizationOverride.withLanguage("de") { #expect(details.validityText == "Diese Signatur ist gültig.") }
    }

    @Test(.enabled(if: SecurityAssessmentTests.canSign))
    func adHocSignaturesAndTheHardenedRuntimeFlagAreShown() async throws {
        let directory = try TemporaryDirectory()
        let hardened = directory.url("hardened-tool")
        let plain = directory.url("plain-tool")
        try FileManager.default.copyItem(atPath: "/bin/ls", toPath: hardened.path)
        try FileManager.default.copyItem(atPath: "/bin/ls", toPath: plain.path)
        _ = try Fixtures.run("/usr/bin/codesign", ["--force", "--sign", "-", "--options", "runtime", hardened.path])
        _ = try Fixtures.run("/usr/bin/codesign", ["--force", "--sign", "-", plain.path])
        let assessment = SecurityAssessment(processRunner: ProcessScript { _ in Self.spctlRejected })

        let hardenedDetails = await assessment.signatureDetails(of: hardened)
        #expect(hardenedDetails.isAdHoc)
        #expect(hardenedDetails.isHardenedRuntime)
        #expect(hardenedDetails.validity == .valid)
        #expect(hardenedDetails.certificateSummaries.isEmpty)
        #expect(hardenedDetails.isNotarized == false)
        #expect(hardenedDetails.timestamp == nil)

        let plainDetails = await assessment.signatureDetails(of: plain)
        #expect(plainDetails.isAdHoc)
        #expect(!plainDetails.isHardenedRuntime)

        let text = try directory.createFile("notes.txt", contents: "text")
        let unsigned = await assessment.signatureDetails(of: text)
        #expect(unsigned.validity == .unsigned)
        LocalizationOverride.withLanguage("en") { #expect(unsigned.validityText == "This item isn’t signed.") }
    }

    @Test func pkgutilReportsAreParsed() throws {
        let url = URL(fileURLWithPath: "/tmp/Setup.pkg")
        let signed = SecurityAssessment.parsePkgutil(ProcessResult(exitStatus: 0, standardOutput: Data(Self.developerPackage.utf8)), url: url)
        #expect(signed.signature == .signed(signer: "Developer ID Installer: Example Corp (ABCDE12345)", teamIdentifier: "ABCDE12345",
                                            identifier: nil, isApple: false))
        #expect(signed.validity == .valid)
        #expect(signed.teamIdentifier == "ABCDE12345")
        #expect(signed.certificateSummaries == ["Developer ID Installer: Example Corp (ABCDE12345)", "Developer ID Certification Authority", "Apple Root CA"])
        #expect(signed.certificateData.isEmpty)
        #expect(signed.timestamp == Date(timeIntervalSince1970: 1_685_613_600))
        #expect(signed.isTimestampTrusted)
        #expect(signed.isNotarized == true)

        let unnotarized = Self.developerPackage.replacingOccurrences(of: "   Notarization: trusted by the Apple notary service\n", with: "")
        #expect(SecurityAssessment.parsePkgutil(ProcessResult(exitStatus: 0, standardOutput: Data(unnotarized.utf8)), url: url).isNotarized == false)

        let unsigned = SecurityAssessment.parsePkgutil(ProcessResult(exitStatus: 1, standardOutput: Data("Package \"x.pkg\":\n   Status: no signature\n".utf8)), url: url)
        #expect(unsigned.signature == .unsigned)
        #expect(unsigned.validity == .unsigned)

        let revokedText = "Package \"x.pkg\":\n   Status: signed by a certificate that has since been revoked\n   Certificate Chain:\n    1. Developer ID Installer: Old Corp (ZYXWV98765)\n"
        let revoked = SecurityAssessment.parsePkgutil(ProcessResult(exitStatus: 1, standardOutput: Data(revokedText.utf8)), url: url)
        #expect(revoked.validity == .invalid(reason: "signed by a certificate that has since been revoked"))
        #expect(revoked.certificateSummaries == ["Developer ID Installer: Old Corp (ZYXWV98765)"])

        let appleText = "Package \"Update.pkg\":\n   Status: signed Apple Software\n   Certificate Chain:\n    1. Software Update\n    2. Apple Software Update Certification Authority\n    3. Apple Root CA\n"
        let apple = SecurityAssessment.parsePkgutil(ProcessResult(exitStatus: 0, standardOutput: Data(appleText.utf8)), url: url)
        #expect(apple.signature == .signed(signer: "Software Update", teamIdentifier: nil, identifier: nil, isApple: true))
        #expect(apple.isNotarized == nil)
        #expect(apple.timestamp == nil)
    }

    @Test func installerPackagesAreCheckedWithPkgutilAndGatekeeper() async throws {
        let directory = try TemporaryDirectory()
        let package = try directory.createFile("Setup.pkg", contents: "xar!")
        let pkgutil = URL(fileURLWithPath: "/fake/pkgutil")
        let script = ProcessScript { request in
            request.executable == pkgutil ? .text(Self.developerPackage) : .init(status: 0, error: "accepted\nsource=Notarized Developer ID\n")
        }
        let assessment = SecurityAssessment(processRunner: script, spctlURL: URL(fileURLWithPath: "/fake/spctl"), pkgutilURL: pkgutil)
        let details = await assessment.signatureDetails(of: package)
        #expect(details.teamIdentifier == "ABCDE12345")
        #expect(details.gatekeeper == .accepted(source: "Notarized Developer ID"))
        #expect(script.requests.first { $0.executable == pkgutil }?.arguments == ["--check-signature", package.path])
        #expect(script.requests.contains { $0.arguments.prefix(3) == ["--assess", "--type", "install"] })

        let failing = SecurityAssessment(processRunner: ProcessScript { _ in .init(thrown: ExplorerError(.timeout)) }, pkgutilURL: pkgutil)
        let unknown = await failing.signatureDetails(of: package)
        #expect(unknown.validity == .unsigned)
        #expect(unknown.gatekeeper == .notAssessed)
    }

    @Test func teamIdentifiersComeFromTheSubject() {
        #expect(SecurityAssessment.teamIdentifier(inSubject: "Developer ID Application: Example Corp (ABCDE12345)") == "ABCDE12345")
        #expect(SecurityAssessment.teamIdentifier(inSubject: "Apple Root CA") == nil)
        #expect(SecurityAssessment.teamIdentifier(inSubject: "Example (short)") == nil)
        #expect(SecurityAssessment.teamIdentifier(inSubject: "Example (abcde12345)") == nil)
    }
}
