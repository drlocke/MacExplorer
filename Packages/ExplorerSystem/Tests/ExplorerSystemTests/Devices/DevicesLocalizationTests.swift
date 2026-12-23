import ExplorerCore
import Foundation
import Testing
@testable import ExplorerSystem

/// The strings of the volume, network, cloud and device services in the shared ExplorerSystem
/// catalog, checked with Core's ``LocalizationAudit`` (D-12, D-39, D-40, MAC-G088, OPS-G040).
struct DevicesLocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerSystem/Resources/ExplorerSystem.xcstrings")
    static var catalogExists: Bool { FileManager.default.fileExists(atPath: catalogURL.path) }

    /// The key prefixes of this work package.
    static let prefixes = ["autoplay.", "burn.", "capacity.", "cloud.", "cloudSpace.", "device.", "diskImage.", "eject.", "format.", "network.", "provider.",
                           "remote.", "sharing.", "volume."]
    /// The source folders of this work package.
    static let sourceFolders = ["Volumes", "Network", "Cloud", "Devices", "Displays"]

    /// Keys with integer placeholders that are not counts.
    static let nonCountKeys: Set<String> = []

    /// Buttons and command titles, which use title case in English.
    static let titleCasePatterns = [
        #"^burn\.(image|files|finish|erase)\.title$"#,
        #"^eject\.(busy\.(forceEject|tryAgain)|force\.confirm|scope\.(eject|ejectAll)|trash\.(eject|ejectAll|emptyAndEject|emptyAndEjectAll|ejectAnyway))$"#,
        #"^cloud\.(keepOnDevice|freeUpSpace|downloadNow|pauseSync|resumeSync|resolveConflicts|excludeFromSync|conflict\.keep.*|resume\..*)$"#,
        #"^network\.(forgetPassword\.(title|button)|host\.(connectAs|disconnect)|disconnect\.button)$"#,
        #"^remote\.(screenSharing|rdp)\.title$"#, #"^remote\.rdp\.openAppStore$"#,
        #"^diskImage\.(show|license\.(agree|disagree))$"#, #"^volume\.changePassword\.title$"#, #"^format\.erase$"#, #"^sharing\.openSettings$"#,
    ]

    static func ownKeys(_ catalog: LocalizationAudit.Catalog) -> Set<String> {
        Set(catalog.keys.filter { key in prefixes.contains { key.hasPrefix($0) } })
    }

    @Test(.enabled(if: DevicesLocalizationTests.catalogExists))
    func keysPassTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let own = Self.ownKeys(catalog)
        #expect(own.count > 250)
        let findings = LocalizationAudit.audit(catalog, options: .init(nonCountKeys: Self.nonCountKeys, titleCaseKeyPatterns: Self.titleCasePatterns))
            .filter { own.contains($0.key) }
        #expect(findings.isEmpty, "\(findings.prefix(30))")
    }

    @Test(.enabled(if: DevicesLocalizationTests.catalogExists))
    func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        var used = Set<String>()
        for folder in Self.sourceFolders {
            used.formUnion(try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerSystem/" + folder)))
        }
        let own = Self.ownKeys(catalog)
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
            .filter { finding in Self.prefixes.contains { finding.key.hasPrefix($0) } }
            .filter { $0.rule != .unusedKey || own.contains($0.key) }
        #expect(findings.isEmpty, "\(findings.prefix(30))")
        #expect(used.allSatisfy { key in Self.prefixes.contains { key.hasPrefix($0) } }, "the sources use only this package's prefixes")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerSystemResources.bundle, table: "ExplorerSystem")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func lookupsFollowTheForcedLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { loc("volume.status.notMounted") } == "Not mounted")
        #expect(LocalizationOverride.withLanguage("de") { loc("volume.status.notMounted") } == "Nicht aktiviert")
        #expect(LocalizationOverride.withLanguage("fr") { loc("volume.status.notMounted") } == "Not mounted", "English is the fallback")
        #expect(LocalizationOverride.withLanguage("de-AT") { loc("volume.fallback.usbDrive") } == "USB-Laufwerk")
    }

    /// D-12, D-39, D-40: the German terms of this area.
    @Test func germanTerminology() {
        #expect(LocalizationOverride.withLanguage("de") { EjectPlan.ejectButtonTitle } == "Auswerfen")
        #expect(LocalizationOverride.withLanguage("de") { DiskImageService.mountingText("A") }.contains("aktiviert"), "Mount is „Aktivieren“")
        #expect(LocalizationOverride.withLanguage("de") { VolumeTrashInspector.title(for: VolumeTrashSummary(
            volumeID: VolumeID(rawValue: "x"), volumeName: "X", itemCount: 2, allocatedSize: nil)) }.contains("Papierkorb"))
        #expect(LocalizationOverride.withLanguage("de") { VolumeTrashInspector.title(for: VolumeTrashSummary(
            volumeID: VolumeID(rawValue: "x"), volumeName: "X", itemCount: 2, allocatedSize: nil)) }.contains("Objekte"))
        #expect(LocalizationOverride.withLanguage("de") { NetworkMounter.disconnectButtonTitle } == "Trennen")
        #expect(LocalizationOverride.withLanguage("de") { CloudSharingInfo(role: .owner, permissions: .readWrite).detailsLine } == "Von dir geteilt",
                "informal „du“")
    }
}
