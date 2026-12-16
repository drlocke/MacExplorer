import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

struct DisplayNameFormatterTests {
    private typealias F = CoreModelFixtures
    private let hiding = DisplayNameFormatter(showsExtensions: false)
    private let showing = DisplayNameFormatter()

    @Test func extensionsAreShownByDefault() {
        #expect(showing.displayName(for: F.file("report.pdf")) == "report.pdf")
        #expect(showing.displayName(for: F.file("Safari.app", kind: .package, contentType: .applicationBundle)) == "Safari.app")
        #expect(showing.displayName(for: F.file("flagged.pdf", flags: .extensionHidden)) == "flagged.pdf")
        #expect(DisplayNameFormatter().showsExtensions)
    }

    @Test func hideModeHidesKnownExtensions() {
        #expect(hiding.displayName(for: F.file("report.pdf")) == "report")
        #expect(hiding.displayName(for: F.file("data.xyz123")) == "data.xyz123")
        #expect(hiding.displayName(for: F.file("Safari.app", kind: .package, contentType: .applicationBundle)) == "Safari")
        #expect(hiding.displayName(for: F.file("invoice.pdf.app", kind: .package, contentType: .applicationBundle)) == "invoice.pdf.app")
        #expect(hiding.displayName(for: F.file("photo.jpg.command")) == "photo.jpg.command")
        #expect(hiding.displayName(for: F.folder("Project.v2")) == "Project.v2")
        #expect(hiding.displayName(for: F.file(".bashrc")) == ".bashrc")
    }

    @Test func finderHideExtensionFlagIsHonouredOnlyInHideMode() {
        let flagged = F.file("data.xyz123", flags: .extensionHidden)
        #expect(hiding.displayName(for: flagged) == "data")
        #expect(showing.displayName(for: flagged) == "data.xyz123")
    }

    @Test func injectedKnownTypeCheck() {
        let onlyPDF = DisplayNameFormatter(showsExtensions: false, isKnownExtension: { $0 == "pdf" })
        #expect(onlyPDF.displayName(for: F.file("a.pdf")) == "a")
        #expect(onlyPDF.displayName(for: F.file("a.txt")) == "a.txt")
        #expect(DisplayNameFormatter.isDeclaredTypeExtension("pdf"))
        #expect(!DisplayNameFormatter.isDeclaredTypeExtension("xyz123"))
        #expect(!DisplayNameFormatter.isDeclaredTypeExtension(""))
    }

    @Test func typeAheadMatchesTheDisplayedName() {
        let item = F.file("report.pdf")
        #expect(hiding.displayName(for: item).lowercased().hasPrefix("rep"))
        #expect(showing.displayName(for: item).lowercased().hasPrefix("rep"))
    }

    @Test func displayCodecHook() {
        #expect(DisplayNameFormatter.defaultDisplayComponent("AC:DC.txt") == "AC/DC.txt")
        let codec = DisplayNameFormatter(displayComponent: { $0.uppercased() })
        #expect(codec.displayComponent("abc") == "ABC")
        let context = PropertyValueContext(homeDirectory: F.home)
        #expect(F.file("AC:DC.txt").propertyValue(for: .fileName, context: context) == .string("AC/DC.txt"))
    }

    @Test func renameEditsTheBaseName() {
        let item = F.file("report.final.pdf")
        let range = showing.editableRange(for: item)
        #expect(String(showing.displayName(for: item)[range]) == "report.final")
        let hidden = hiding.editableRange(for: item)
        #expect(String(hiding.displayName(for: item)[hidden]) == "report.final")
        let folder = F.folder("My.Folder")
        #expect(String(showing.displayName(for: folder)[showing.editableRange(for: folder)]) == "My.Folder")
    }
}
