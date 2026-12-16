import ExplorerCore
import Foundation
import Testing
@testable import ExplorerPreview

/// The ExplorerPreview String Catalog checked with Core's ``LocalizationAudit`` (PANE-165,
/// MAC-G088) and lookups in both languages.
struct LocalizationTests {
    static let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let catalogURL = packageRoot.appendingPathComponent("Sources/ExplorerPreview/Resources/ExplorerPreview.xcstrings")

    /// Keys with integer placeholders that are not counts (sizes, positions, seconds).
    static let nonCountKeys: Set<String> = [
        "preview.image.accessibility.pixels %lld %lld", "preview.image.dimensions %lld %lld", "preview.image.page %lld %lld",
        "preview.pdf.find.position %lld %lld", "preview.pdf.page %lld %lld", "preview.table.column %lld", "quickLook.announcement %@ %lld %lld",
        "slideShow.speed.fast %lld", "slideShow.speed.medium %lld", "slideShow.speed.slow %lld",
    ]

    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerPreviewResources.bundle.bundleURL.pathExtension == "bundle")
    }

    @Test func catalogPassesTheAudit() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        #expect(catalog.keys.count > 150)
        let findings = LocalizationAudit.audit(catalog, options: .init(
            allowedKeyPrefixes: ["preview.", "a11y.badge.", "quickLook.", "slideShow."], nonCountKeys: Self.nonCountKeys
        ))
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func everyKeyIsUsedAndEveryUsedKeyExists() throws {
        let catalog = try LocalizationAudit.Catalog(contentsOf: Self.catalogURL)
        let used = try LocalizationAudit.sourceKeys(inSwiftFilesAt: Self.packageRoot.appendingPathComponent("Sources/ExplorerPreview"))
        let findings = LocalizationAudit.auditUsage(of: catalog, sourceKeys: used)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func compiledBundleHasTheSameKeysAndPlaceholdersInEnglishAndGerman() {
        let findings = LocalizationAudit.auditBundle(ExplorerPreviewResources.bundle, table: "ExplorerPreview")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func stateMessagesInBothLanguages() {
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.state.empty") } == "Select a file to preview.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.state.empty") } == "Wähle die Datei aus, die in der Vorschau angezeigt werden soll.")
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.state.noPreview") } == "No preview available.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.state.noPreview") } == "Keine Vorschau verfügbar.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.state.error \("PDF")") }
            == "Für diese Datei kann aufgrund eines Fehlers in der Vorschau „PDF“ keine Vorschau angezeigt werden.")
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.state.timedOut") } == "Preview is taking too long.")
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.state.timedOut") } == "Die Vorschau dauert zu lange.")
    }

    @Test(arguments: [(0, "0 items selected", "0 Objekte ausgewählt"), (1, "1 item selected", "1 Objekt ausgewählt"),
                      (2, "2 items selected", "2 Objekte ausgewählt"), (1234, "1,234 items selected", "1.234 Objekte ausgewählt")])
    func pluralsForCounts(count: Int, english: String, german: String) {
        #expect(LocalizationOverride.withLanguage("en") { loc("preview.state.multiple \(count)") } == english)
        #expect(LocalizationOverride.withLanguage("de") { loc("preview.state.multiple \(count)") } == german)
    }

    @Test func germanUsesTheDecidedTerms() {
        LocalizationOverride.withLanguage("de") {
            #expect(loc("preview.action.previewAnyway") == "Trotzdem anzeigen")
            #expect(loc("preview.action.downloadNow") == "Jetzt laden")
            #expect(loc("preview.archive.extractAll") == "Alle extrahieren\u{00A0}…")
            #expect(loc("preview.link.showOriginal") == "Original zeigen")
            #expect(loc("preview.media.captionSettings") == "Untertiteleinstellungen\u{00A0}…")
            #expect(loc("preview.model.resetView") == "Ansicht zurücksetzen")
            #expect(loc("preview.font.install") == "Schrift installieren")
            #expect(loc("preview.structured.source") == "Quelle")
            #expect(loc("preview.web.blocked") == "Externe Inhalte und Skripte sind in der Vorschau blockiert.")
        }
    }

    @Test func fontSampleFollowsTheLanguage() {
        #expect(LocalizationOverride.withLanguage("en") { FontPreviewContent.sampleSentence } == "The quick brown fox jumps over the lazy dog")
        #expect(LocalizationOverride.withLanguage("de") { FontPreviewContent.sampleSentence } == "Victor jagt zwölf Boxkämpfer quer über den großen Sylter Deich")
    }
}
