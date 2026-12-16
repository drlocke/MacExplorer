import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerDialogsUI

/// A Launch Services fake that records the changes (nothing touches the user's defaults).
nonisolated final class RecordingDefaultApps: DefaultAppsProviding, @unchecked Sendable {
    static let preview = ApplicationInfo(url: URL(filePath: "/System/Applications/Preview.app"), bundleIdentifier: "com.apple.Preview", name: "Preview")
    static let reader = ApplicationInfo(url: URL(filePath: "/Applications/PDF Reader.app"), bundleIdentifier: "com.example.reader", name: "PDF Reader")
    static let safari = ApplicationInfo(url: URL(filePath: "/Applications/Safari.app"), bundleIdentifier: "com.apple.Safari", name: "Safari")
    static let mail = ApplicationInfo(url: URL(filePath: "/System/Applications/Mail.app"), bundleIdentifier: "com.apple.mail", name: "Mail")

    private let lock = NSLock()
    private var typeDefaults: [String: ApplicationInfo] = [UTType.pdf.identifier: preview]
    private var schemeDefaults: [String: ApplicationInfo] = ["http": safari, "https": safari, "mailto": mail]
    private var changes: [String] = []

    var recorded: [String] { lock.withLock { changes } }

    func defaultApplication(for contentType: UTType) async -> ApplicationInfo? { lock.withLock { typeDefaults[contentType.identifier] } }
    func applications(for contentType: UTType) async -> [ApplicationInfo] {
        contentType == .pdf ? [Self.preview, Self.reader] : [Self.preview]
    }
    func defaultApplication(forURLScheme scheme: String) async -> ApplicationInfo? { lock.withLock { schemeDefaults[scheme] } }
    func applications(forURLScheme scheme: String) async -> [ApplicationInfo] {
        switch scheme {
        case "http", "https": [Self.safari]
        case "mailto": [Self.mail]
        default: []
        }
    }
    func setDefaultApplication(_ applicationURL: URL, for contentType: UTType) async throws(ExplorerError) {
        lock.withLock {
            changes.append("type:\(contentType.identifier)=\(applicationURL.lastPathComponent)")
            typeDefaults[contentType.identifier] = applicationURL.lastPathComponent == "PDF Reader.app" ? Self.reader : Self.preview
        }
    }
    func setDefaultApplication(_ applicationURL: URL, forURLScheme scheme: String) async throws(ExplorerError) {
        lock.withLock { changes.append("scheme:\(scheme)=\(applicationURL.lastPathComponent)") }
    }
}

/// Default Apps (DEV-188): the searchable type table and the URL-scheme section.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DefaultAppsSheetTests {
    @Test func theTableListsCommonTypesWithTheirDefaultsAndIsSearchable() async throws {
        let provider = RecordingDefaultApps()
        let model = DefaultAppsModel(provider: provider)
        await model.load()
        #expect(model.typeRows.count == DefaultAppsModel.commonTypes.count)
        let pdf = try #require(model.typeRows.first { $0.id == "type:" + UTType.pdf.identifier })
        #expect(pdf.defaultApp?.name == "Preview")
        #expect(pdf.extensions == ".pdf")
        #expect(pdf.candidates.map(\.name) == ["Preview", "PDF Reader"])
        model.searchText = "pdf"
        #expect(model.visibleTypeRows.map(\.id) == [pdf.id], "the search filters by type and extension")
        model.searchText = ""
        let sheet = DefaultAppsSheet(model: model)
        #expect(sheet.typeTable.numberOfRows == model.typeRows.count)
        sheet.searchField.stringValue = ".pdf"
        sheet.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: sheet.searchField))
        #expect(sheet.typeTable.numberOfRows == 1)
    }

    @Test func changingARowSetsTheDefaultAtOnce() async throws {
        let provider = RecordingDefaultApps()
        let model = DefaultAppsModel(provider: provider)
        await model.load()
        let sheet = DefaultAppsSheet(model: model)
        let pdfID = "type:" + UTType.pdf.identifier
        await sheet.choose(appID: RecordingDefaultApps.reader.id, forRow: pdfID)
        #expect(provider.recorded == ["type:\(UTType.pdf.identifier)=PDF Reader.app"], "setDefaultApplication is called for the type")
        #expect(model.typeRows.first { $0.id == pdfID }?.defaultApp?.name == "PDF Reader")
        let index = try #require(model.visibleTypeRows.firstIndex { $0.id == pdfID })
        #expect(sheet.popUp(forRow: index, in: sheet.typeTable)?.titleOfSelectedItem == "PDF Reader")
    }

    @Test func theURLSchemeSectionListsTheSixSchemesWithTheirHandlers() async throws {
        let provider = RecordingDefaultApps()
        let model = DefaultAppsModel(provider: provider)
        await model.load()
        #expect(model.schemeRows.map(\.title) == ["http", "https", "mailto", "ftp", "vnc", "ssh"])
        #expect(model.schemeRows.first { $0.title == "https" }?.defaultApp?.name == "Safari")
        #expect(model.schemeRows.first { $0.title == "mailto" }?.defaultApp?.name == "Mail")
        let sheet = DefaultAppsSheet(model: model)
        #expect(sheet.schemeTable.numberOfRows == 6)
        await sheet.choose(appID: RecordingDefaultApps.safari.id, forRow: "scheme:http")
        #expect(provider.recorded == ["scheme:http=Safari.app"])
        #expect(withLanguage("de") { loc("defaultApps.title") } == "Standard-Apps")
        #expect(withLanguage("en") { loc("defaultApps.column.app") } == "Default App")
    }

    @Test func theCoordinatorShowsTheWindow() async throws {
        let fixture = try await CoordinatorFixture.make()
        let coordinator = fixture.coordinator
        let provider = RecordingDefaultApps()
        let task = Task { await coordinator.showDefaultApps(provider: provider) }
        let presentation = try await fixture.base.waitForPresentation()
        #expect(presentation.placement == .window)
        let sheet = try #require(coordinator.currentDefaultAppsSheet)
        sheet.doneButton.performClick(nil)
        await task.value
    }
}
