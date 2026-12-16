import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// The window states the accessibility audits walk (A11Y-G130's list, the states a hosted test
/// can reach without dialogs on screen).
enum AuditState: String, CaseIterable {
    case searchResults, searchEmpty, detailsGrouped, detailsDescending, largeIcons, list, tiles, content, home, homeCollapsed, thisMac, gallery,
         deepTree, manyTabs, previewPane, previewImage, previewPDF, previewNone, detailsPane, emptyFolder, accessDenied, addressEditing,
         renaming, renamingInvalidCharacter, hiddenAndCut

    /// The number of parts the states are walked in (each part well within the suite's time
    /// limit; the search states wait for their crawl).
    nonisolated static let partCount = 4

    /// The indices of the parts (the arguments of the audit tests).
    nonisolated static let parts = Array(0..<partCount)

    /// The states of one part: every ``partCount``-th state, so the slow search states fall into
    /// different parts.
    static func part(_ index: Int) -> [AuditState] {
        allCases.enumerated().filter { $0.offset % partCount == index }.map(\.element)
    }
}

/// The audit fixture: a folder tree with tagged, hidden, locked and alias items, a picture, a PDF,
/// a file without a preview and a long German name (A11Y-G130); the hidden item is listed and an
/// item cut in ``AuditState/hiddenAndCut``.
@MainActor
struct AuditFixture {
    let fixture: AppTestFixture
    let window: WindowModel
    let folder: URL
    let empty: URL
    let denied: URL
    let deep: URL

    static let longGermanName = "Jahresabschlussprüfungsunterlagen 2026 – endgültige Fassung.xlsx"

    static func make() async throws -> AuditFixture {
        let fixture = try await AppTestFixture.make()
        try fixture.prepareKeyboard()
        let folder = try fixture.folder("Documents/Audit")
        for index in 1...12 { try fixture.file("Documents/Audit/Report \(index).txt", contents: String(repeating: "x", count: index * 100)) }
        try fixture.file("Documents/Audit/\(longGermanName)")
        let tagged = try fixture.file("Documents/Audit/Tagged.txt")
        let attribute = FinderTag.userTagsAttribute(for: [FinderTag(name: "Work", color: .blue)])
        _ = attribute.withUnsafeBytes { setxattr(tagged.path, FinderTag.userTagsAttributeName, $0.baseAddress, $0.count, 0, 0) }
        try fixture.file("Documents/Audit/.hidden-notes.txt")
        let locked = try fixture.file("Documents/Audit/Locked.txt")
        try FileManager.default.setAttributes([.immutable: true], ofItemAtPath: locked.path)
        let target = try fixture.folder("Documents/Audit/Projects")
        let bookmark = try target.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil)
        try URL.writeBookmarkData(bookmark, to: folder.appending(component: "Projects alias"))
        let deep = try fixture.folder("Documents/Audit/Projects/2026/Q1/Invoices")
        try fixture.picture("Documents/Audit/Picture.png")
        try Self.writePDF(to: folder.appending(component: "Guide.pdf"))
        try Data((0..<4_096).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: folder.appending(component: "Data.bin"))
        let empty = try fixture.folder("Documents/Empty")
        let denied = try fixture.folder("Documents/Denied")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
        let window = try await fixture.openWindow(at: folder)
        try fixture.makeKey(window)
        return AuditFixture(fixture: fixture, window: window, folder: folder, empty: empty, denied: denied, deep: deep)
    }

    /// A one-page PDF with a line of text.
    static func writePDF(to url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 300, height: 200)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        context.beginPDFPage(nil)
        let line = NSAttributedString(string: "Audit guide", attributes: [.font: NSFont.systemFont(ofSize: 18)])
        let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(line), CFRange(location: 0, length: line.length),
                                             CGPath(rect: box.insetBy(dx: 20, dy: 20), transform: nil), nil)
        CTFrameDraw(frame, context)
        context.endPDFPage()
        context.closePDF()
    }

    /// Restores the permissions and flags the test changed, then tears the fixture down.
    func tearDown() {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: denied.path)
        try? FileManager.default.setAttributes([.immutable: false], ofItemAtPath: folder.appending(component: "Locked.txt").path)
        fixture.tearDown()
    }

    var tab: TabModel { window.activeTab! }

    /// Puts the window into a state; returns its `NSWindow`.
    func enter(_ state: AuditState) async throws -> NSWindow {
        let nsWindow = try #require(try fixture.assembly(of: window).window)
        let target = fixture.environment.menuTarget
        let tab = try #require(window.activeTab)
        func show(_ location: Location) async throws {
            if tab.location != location {
                _ = await tab.navigate(to: location)
            }
            try await fixture.waitUntilLoaded(tab)
        }
        switch state {
        case .detailsGrouped:
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .details; $0.groupBy = .type }
        case .detailsDescending:
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .details; $0.groupBy = nil; $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)] }
        case .largeIcons:
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .largeIcons }
        case .list:
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .list }
        case .tiles:
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .tiles }
        case .content:
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .content }
        case .searchResults, .searchEmpty:
            // In place, as a search typed into the window: the Details tab that shows the folder's
            // items becomes the results and comes back afterwards (``leave(_:window:)``).
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .details }
            let scope = SearchScope(location: .appFolder(folder), includesSubfolders: true)
            let query = state == .searchResults ? "Report" : "nothing-matches-this"
            _ = await tab.navigate(to: SearchURLCodec.Decoded(query: query).location(defaultScope: scope, options: SearchOptions(snapshotOf: fixture.app.settings)))
            let searchTab = tab
            // A crawled search keeps running for its live updates (SRCH-028) once it has settled.
            // Under the full parallel run the crawl competes with every package's tests, so the
            // wait is generous; the results state also waits for its rows.
            try await eventuallyOnMain(timeout: .seconds(45), "the search settles") {
                let settled = (searchTab.search.run?.isSettled == true || !searchTab.search.isRunning) && searchTab.directory != nil
                return settled && (state == .searchEmpty || searchTab.listedNames.contains("Report 1.txt"))
            }
        case .home:
            try await show(.home)
        case .homeCollapsed:
            // Home with its Recent section collapsed (the section's own state, not hidden).
            var expanded = fixture.app.settings[AppSettings.Keys.uiHomeExpandedSections]
            expanded[AppSettings.HomeSectionID.recent.rawValue] = false
            _ = fixture.app.stores.settings.set(expanded, for: AppSettings.Keys.uiHomeExpandedSections)
            try await show(.home)
        case .thisMac:
            try await show(.thisMac)
        case .gallery:
            try await show(.gallery)
        case .deepTree:
            try await show(.appFolder(deep))
            _ = await target.perform(.navExpandToCurrentFolder)?.value
        case .manyTabs:
            try await show(.appFolder(folder))
            for _ in 0..<14 { window.openTab(at: .appFolder(folder), activate: false) }
        case .previewPane, .previewImage, .previewPDF, .previewNone:
            try await show(.appFolder(folder))
            _ = await target.perform(.viewPreviewPane)?.value
            let name = switch state {
            case .previewImage: "Picture.png"
            case .previewPDF: "Guide.pdf"
            case .previewNone: "Data.bin"
            default: "Report 1.txt"
            }
            try await fixture.select([folder.appending(component: name)], in: tab)
            await settle(600)
        case .detailsPane:
            try await show(.appFolder(folder))
            _ = await target.perform(.viewDetailsPane)?.value
            try await fixture.select([folder.appending(component: "Report 2.txt")], in: tab)
        case .emptyFolder:
            try await show(.appFolder(empty))
        case .accessDenied:
            _ = await tab.navigate(to: .appFolder(denied))
            await settle(500)
        case .addressEditing:
            try await show(.appFolder(folder))
            let editor = try await AppE2E.AddressBarE2ETests.beginEditing(in: window, fixture: fixture)
            editor.selectAll(nil)
            editor.insertText(folder.path + "/Re", replacementRange: editor.selectedRange())
        case .renaming, .renamingInvalidCharacter:
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .details }
            try await fixture.select([folder.appending(component: "Report 3.txt")], in: tab)
            try await fixture.focusItemList(of: tab)
            _ = await target.perform(.fileRename)?.value
            if state == .renamingInvalidCharacter {
                // A colon typed into the name: the field refuses it and its popover explains why.
                try await eventuallyOnMain(timeout: .seconds(10), "the inline editor edits") {
                    (nsWindow.firstResponder as? NSTextView)?.isFieldEditor == true
                }
                let editor = try fixture.fieldEditor(of: window)
                editor.insertText(":", replacementRange: editor.selectedRange())
            }
        case .hiddenAndCut:
            try await show(.appFolder(folder))
            tab.updateView { $0.layout = .details }
            if !fixture.app.settings[AppSettings.Keys.viewShowHiddenItems] { _ = await target.perform(.viewHiddenItems)?.value }
            try await eventuallyOnMain(timeout: .seconds(5), "the hidden item is listed") { tab.listedNames.contains(".hidden-notes.txt") }
            try await fixture.select([folder.appending(component: "Report 4.txt")], in: tab)
            _ = await target.perform(.editCut)?.value
        }
        await settle(400)
        nsWindow.layoutIfNeeded()
        nsWindow.displayIfNeeded()
        return nsWindow
    }

    /// Leaves a state (closes editors, panes and extra tabs).
    func leave(_ state: AuditState, window nsWindow: NSWindow) async {
        let target = fixture.environment.menuTarget
        switch state {
        case .addressEditing:
            (try? fixture.assembly(of: window))?.controller.navigationBar.addressBar.endEditing()
        case .renaming, .renamingInvalidCharacter:
            nsWindow.makeFirstResponder(nil)
        case .deepTree:
            // The startup disk's folders collapse again: with the tree open at "/", showing
            // hidden items (hiddenAndCut) probes "/home", whose automount can block a listing
            // queue of the process for good (reported to ExplorerModel/ExplorerFileSystem).
            let tree = window.navigationTree
            for id in tree.expandedIDs.filter({ $0.contains("/") }).sorted(by: { $0.count > $1.count }) { tree.collapse(id) }
        case .homeCollapsed:
            var expanded = fixture.app.settings[AppSettings.Keys.uiHomeExpandedSections]
            expanded[AppSettings.HomeSectionID.recent.rawValue] = true
            _ = fixture.app.stores.settings.set(expanded, for: AppSettings.Keys.uiHomeExpandedSections)
        case .hiddenAndCut:
            if fixture.app.settings[AppSettings.Keys.viewShowHiddenItems] { _ = await target.perform(.viewHiddenItems)?.value }
        case .manyTabs:
            for tab in window.tabs.dropFirst() { window.closeTab(tab) }
        case .searchResults, .searchEmpty:
            // The search tab comes back to its folder.
            if let tab = window.activeTab {
                _ = await tab.navigate(to: .appFolder(folder))
                try? await fixture.waitUntilLoaded(tab)
            }
        case .previewPane, .previewImage, .previewPDF, .previewNone:
            _ = await target.perform(.viewPreviewPane)?.value
        case .detailsPane:
            _ = await target.perform(.viewDetailsPane)?.value
        default:
            break
        }
        await settle(100)
    }
}

extension AppE2E {
    /// The automated accessibility audits (A11Y-G130, A11Y-G136): an in-process walk of the real
    /// window's accessibility tree in every reachable state, in English and German (D-43):
    /// actionable elements have names, hit regions of at least 20 pt and consistent parents; no
    /// label is clipped. Label-in-name is ``LabelInNameE2ETests``, target sizes
    /// ``TargetSizeE2ETests``.
    @Suite(.timeLimit(.minutes(5))) struct AccessibilityAuditE2ETests {
        /// The issues of every state in one language.
        static func issues(language: String, states: [AuditState] = AuditState.allCases, check: (NSWindow) -> [String]) async throws -> [String: [String]] {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = language
            defer { LocalizationOverride.globalLanguage = previous }
            let audit = try await AuditFixture.make()
            defer { audit.tearDown() }
            var result: [String: [String]] = [:]
            for state in states {
                let window = try await audit.enter(state)
                let found = check(window)
                if !found.isEmpty { result["\(language) \(state.rawValue)"] = Array(Set(found)).sorted() }
                await audit.leave(state, window: window)
            }
            return result
        }

        /// The issues of every dialog state of A11Y-G130 in one language (Properties tabs, the
        /// conflict dialogs, File Operations, Choose Details, the folder picker, Settings tabs);
        /// a test of its own, so each case stays well within the suite's time limit.
        static func dialogIssues(language: String, check: (NSWindow) -> [String]) async throws -> [String: [String]] {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = language
            defer { LocalizationOverride.globalLanguage = previous }
            let dialogs = try await DialogAuditFixture.make()
            var result: [String: [String]] = [:]
            for state in DialogAuditState.allCases {
                for (name, found) in try await dialogs.walk(state, check: check) {
                    result["\(language) dialog \(name)"] = Array(Set(found)).sorted()
                }
            }
            await dialogs.tearDown()
            return result
        }

        static func report(_ issues: [String: [String]]) -> String {
            issues.keys.sorted().map { state in "\(state):\n  " + (issues[state] ?? []).joined(separator: "\n  ") }.joined(separator: "\n")
        }

        /// Issues of other packages that are reported and not fixed yet, by state (a pattern of the
        /// "<language> <state>" key) and issue: the audit keeps finding them as known issues, every
        /// other issue fails.
        static let knownIssues: [(state: String, pattern: String, note: String)] = []

        /// Fails on every issue that is not a known one; the known ones are recorded as known issues.
        static func expectNoUnknownIssues(_ found: [String: [String]], kind: String) {
            var unknown: [String: [String]] = [:]
            var known: [String: [String]] = [:]
            for (state, issues) in found {
                for issue in issues {
                    if let entry = knownIssues.first(where: { entry in
                        state.range(of: entry.state, options: .regularExpression) != nil && issue.range(of: entry.pattern, options: .regularExpression) != nil
                    }) {
                        known[entry.note, default: []].append("\(state): \(issue)")
                    } else {
                        unknown[state, default: []].append(issue)
                    }
                }
            }
            #expect(unknown.isEmpty, "\(kind):\n\(report(unknown))")
            for (note, issues) in known {
                withKnownIssue(Comment(rawValue: note)) {
                    Issue.record(Comment(rawValue: issues.sorted().joined(separator: "\n")))
                }
            }
        }

        @Test(arguments: ["en", "de"], AuditState.parts)
        func everyStatePassesTheAudit(language: String, part: Int) async throws {
            let found = try await Self.issues(language: language, states: AuditState.part(part)) { AccessibilityWalker.audit($0) }
            Self.expectNoUnknownIssues(found, kind: "audit issues")
        }

        @Test(arguments: ["en", "de"])
        func everyDialogPassesTheAudit(language: String) async throws {
            let found = try await Self.dialogIssues(language: language) { AccessibilityWalker.audit($0) }
            Self.expectNoUnknownIssues(found, kind: "dialog audit issues")
        }

        /// A11Y-G083: at the largest app text size (225 %) in German, Properties (of a document, a
        /// folder, an alias and a volume), the conflict
        /// dialogs, Choose Details, the folder picker and Settings grow with their texts: no label
        /// is clipped and no two controls overlap.
        @Test func dialogsGrowAtTheLargestTextSizeInGerman() async throws {
            let previous = LocalizationOverride.globalLanguage
            LocalizationOverride.globalLanguage = "de"
            defer { LocalizationOverride.globalLanguage = previous }
            let dialogs = try await DialogAuditFixture.make()
            try await dialogs.fixture.set(AppSettings.Keys.accessibilityTextSize, 2.25)
            var found: [String: [String]] = [:]
            for state in [DialogAuditState.properties, .propertiesFolder, .propertiesAlias, .propertiesVolume, .replaceOrSkip, .fileConflicts, .chooseDetails,
                          .folderPicker, .settings] {
                for (name, issues) in try await dialogs.walk(state, check: AccessibilityWalker.growthIssues) {
                    found["de 225 % \(name)"] = Array(Set(issues)).sorted()
                }
            }
            await dialogs.tearDown()
            Self.expectNoUnknownIssues(found, kind: "dialogs at 225 %")
        }

        /// The dialog walk reaches the dialogs' controls (the dialog audits are not vacuous).
        @Test func theDialogWalkReachesEveryDialog() async throws {
            let dialogs = try await DialogAuditFixture.make()
            var reached: [String: Int] = [:]
            for state in DialogAuditState.allCases {
                _ = try await dialogs.walk(state) { window in
                    reached[state.rawValue, default: 0] += AccessibilityWalker.elements(of: window).filter(\.isActionable).count
                    return []
                }
            }
            await dialogs.tearDown()
            for state in DialogAuditState.allCases where state != .settings {
                #expect((reached[state.rawValue] ?? 0) > 1, "\(state.rawValue): the walk reaches its controls (\(reached[state.rawValue] ?? 0))")
            }
            #expect(reached[DialogAuditState.settings.rawValue] != nil, "the Settings tabs are walked")
        }

        /// The walk reaches the window's controls (the audits are not vacuous).
        @Test func theWalkReachesTheChrome() async throws {
            let audit = try await AuditFixture.make()
            defer { audit.tearDown() }
            let window = try await audit.enter(.detailsGrouped)
            let elements = AccessibilityWalker.elements(of: window)
            #expect(elements.count > 50, "\(elements.count) elements")
            #expect(elements.contains { $0.role == .button }, "buttons")
            let roles = Set(elements.compactMap { $0.role?.rawValue })
            #expect(elements.contains { $0.role == .row || $0.role == .cell || $0.role == .outline || $0.role == .table }, "the item list: \(roles.sorted())")
            #expect(elements.filter(\.isActionable).count > 10)
        }
    }
}
