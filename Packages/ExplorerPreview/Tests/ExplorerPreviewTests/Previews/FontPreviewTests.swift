import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// PANE-088: font specimens. Fonts are copied from the system into temporary folders and
/// installed only through a fake installer.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct FontPreviewTests {
    static func content(_ source: URL, installer: FakeFontInstaller) async throws -> (FontPreviewContent, PreviewItem, TemporaryDirectory) {
        let folder = try TemporaryDirectory()
        let url = folder.url(source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: url)
        let item = await PreviewItem.file(url)
        let content = try #require(try await FontPreviewProvider(installer: installer).prepare(item, context: PreviewContext()) as? FontPreviewContent)
        return (content, item, folder)
    }

    @Test(.enabled(if: FontFixtures.singleFont != nil))
    func singleFontShowsNamesAlphabetAndSamples() async throws {
        let installer = FakeFontInstaller()
        let (content, item, folder) = try await Self.content(try #require(FontFixtures.singleFont), installer: installer)
        defer { withExtendedLifetime(folder) {} }
        #expect(content.faces.count == 1)
        let face = try #require(content.faces.first)
        #expect(!face.fullName.isEmpty)
        #expect(face.version?.isEmpty == false)
        #expect(!content.isCollection)
        #expect(!content.isInstalled)
        // The view loads in the window, so load it in German too (the system may be English).
        let controller = LocalizationOverride.withLanguage("de") {
            let controller = content.makeViewController(context: .standalone(item: item))
            _ = ViewTesting.window(for: controller)
            return controller
        } as! FontPreviewViewController
        let specimen = controller.specimenView.string
        #expect(specimen.contains("ABCDEFGHIJKLMNOPQRSTUVWXYZ"))
        #expect(specimen.contains("1234567890"))
        for size in FontPreviewContent.sampleSizes { #expect(specimen.contains("\(Int(size))\n")) }
        #expect(controller.installButton.title == "Schrift installieren")
    }

    @Test(.enabled(if: FontFixtures.singleFont != nil))
    func germanUIUsesTheGermanSampleSentence() async throws {
        let (content, item, folder) = try await Self.content(try #require(FontFixtures.singleFont), installer: FakeFontInstaller())
        defer { withExtendedLifetime(folder) {} }
        let controller = content.makeViewController(context: .standalone(item: item)) as! FontPreviewViewController
        _ = ViewTesting.window(for: controller)
        let german = LocalizationOverride.withLanguage("de") { controller.specimen(for: content.descriptors.value[0]).string }
        #expect(german.contains("Victor jagt zwölf Boxkämpfer quer über den großen Sylter Deich"))
        let english = LocalizationOverride.withLanguage("en") { controller.specimen(for: content.descriptors.value[0]).string }
        #expect(english.contains("The quick brown fox jumps over the lazy dog"))
    }

    @Test(.enabled(if: FontFixtures.collectionFont != nil))
    func collectionsOfferAFacePopUp() async throws {
        let (content, item, folder) = try await Self.content(try #require(FontFixtures.collectionFont), installer: FakeFontInstaller())
        defer { withExtendedLifetime(folder) {} }
        #expect(content.isCollection)
        let controller = content.makeViewController(context: .standalone(item: item)) as! FontPreviewViewController
        _ = ViewTesting.window(for: controller)
        let popUp = try #require(controller.facePopUp)
        #expect(popUp.numberOfItems == content.faces.count)
        controller.showFace(1)
        #expect(controller.selectedFace == 1)
        #expect(popUp.indexOfSelectedItem == 1)
    }

    @Test(.enabled(if: FontFixtures.singleFont != nil))
    func installRegistersTheFontAndTheButtonReadsInstalled() async throws {
        let installer = FakeFontInstaller()
        let (content, item, folder) = try await Self.content(try #require(FontFixtures.singleFont), installer: installer)
        defer { withExtendedLifetime(folder) {} }
        let controller = LocalizationOverride.withLanguage("en") { content.makeViewController(context: .standalone(item: item)) } as! FontPreviewViewController
        _ = ViewTesting.window(for: controller)
        await withCheckedContinuation { continuation in
            LocalizationOverride.withLanguage("en") { controller.install { continuation.resume() } }
        }
        #expect(installer.installedURLs == [item.url])
        #expect(controller.installed)
        #expect(!controller.installButton.isEnabled)
        #expect(installer.isInstalled(postScriptNames: content.faces.map(\.postScriptName)))
    }

    @Test func corruptFontsFail() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("bad.ttf", contents: "not a font")
        let item = await PreviewItem.file(url)
        await #expect(throws: PreviewError.self) { _ = try await FontPreviewProvider(installer: FakeFontInstaller()).prepare(item, context: PreviewContext()) }
    }

    @Test func systemInstallerReportsAvailableFonts() {
        #expect(SystemFontInstaller().isInstalled(postScriptNames: ["Helvetica"]))
        #expect(!SystemFontInstaller().isInstalled(postScriptNames: ["NoSuchFont-Regular-\(UUID().uuidString)"]))
        #expect(!SystemFontInstaller().isInstalled(postScriptNames: []))
    }
}
