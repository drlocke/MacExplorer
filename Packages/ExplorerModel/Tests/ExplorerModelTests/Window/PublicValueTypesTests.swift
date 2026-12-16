import ExplorerCore
import ExplorerSystem
import Foundation
import Testing
@testable import ExplorerModel

/// The Model value types that UI packages had to duplicate or could not fake are publicly
/// constructible (INSIGHTS: DropDecision, NavigationNode, …).
@MainActor
@Suite struct PublicValueTypesTests {
    private let folder = FileItem.folder("/data/Projects")

    @Test func navigationNodesDefaultTheirLabelToTheTitle() {
        let node = NavigationNode(id: "pin:projects", kind: .home, title: "Projects", item: folder, symbolName: "folder",
                                  location: .folderLocation(folder.url), isExpandable: true, isPinned: true)
        #expect(node.accessibilityLabel == "Projects")
        #expect(node.isAvailable && !node.isEjectable && node.dropDestination == .refuse)
        let labelled = NavigationNode(id: "x", kind: .home, title: "Projects", item: folder, isExpandable: false, accessibilityLabel: "Projects, pinned")
        #expect(labelled.accessibilityLabel == "Projects, pinned")
    }

    @Test func pageAndTreeValuesCanBeBuilt() {
        let entry = HomeEntry(item: folder, role: .pinned, isAvailable: true, pinID: UUID(), subtitle: "Documents")
        #expect(entry.id == folder.id && entry.subtitle == "Documents")
        let collection = GalleryCollectionFolder(url: folder.url, name: "Projects")
        #expect(collection.id == folder.url.modelPath)
        let section = GalleryTimeline.Section(id: "2026-09", year: 2026, month: 9, title: "September", itemIDs: [folder.id], startIndex: 0)
        let mark = GalleryTimeline.Mark(sectionID: section.id, fraction: 0, isYear: true, label: "2026")
        let timeline = GalleryTimeline(sections: [section], itemIDs: [folder.id], marks: [mark])
        #expect(timeline.sections.count == 1 && timeline != .empty)
        let trash = DisconnectedTrashVolume(volumeUUID: "UUID", volumeName: "KINGSTON", records: [])
        #expect(trash.id == "UUID")
        let treeEntry = DirectoryTreeEntry(key: .folder(folder.url), item: folder, isExpandable: true)
        #expect(treeEntry.id == .folder(folder.url))
        let group = ContentsGroup(id: "g", label: "A", title: "A (3)", rows: 0..<3, isUnspecified: false)
        #expect(group.count == 3)
    }

    @Test func titlesAndJobStatesCanBeBuilt() {
        let info = TabTitleInfo(baseTitle: "src", identity: "/data/src", ancestorNames: ["data"], kind: .folder, toolTip: "/data/src",
                                symbolName: "folder", truncatesHead: false)
        #expect(info.cachedIcon == "folder")
        let title = DisplayedTabTitle(name: "src", suffix: "ProjectA")
        #expect(title.title.contains("ProjectA"))
        #expect(DisplayedTabTitle(name: "src").suffix == nil)
        let progress = OperationProgress(id: UUID(), kind: .copy, startedAt: Date(timeIntervalSince1970: 0))
        let state = OperationJobState(id: progress.id, progress: progress, origin: OperationOrigin(), isWaitingForUser: false, providerRenames: [],
                                      submittedAt: 0, itemCount: 3)
        #expect(!state.isFinished && state.itemCount == 3)
    }

    @Test func shortcutRowsCanBeBuilt() {
        let chord = PhysicalChord(keyCode: 0x0F, modifiers: [.command])
        let shortcut = EffectiveShortcut(command: .viewRefresh, shortcut: KeyShortcut(KeyChord("r", [.command])), physicalChords: [chord],
                                         displayString: "⌘R", canonicalDisplayString: "⌘R", source: .appShortcut)
        #expect(shortcut.command == .viewRefresh)
        let row = ShortcutDiagnosticsRow(command: .viewRefresh, title: "Refresh", shortcut: shortcut.shortcut, effectiveDisplay: "⌘R", canonicalDisplay: "⌘R",
                                        physicalChords: [chord], status: .ok, isAppShortcut: false)
        #expect(row.status == .ok)
        let report = KeyPressReport(physicalChord: chord, modifierGlyphs: "⌘", matchedCommand: .viewRefresh)
        #expect(report.matchedCommand == .viewRefresh && report.systemOwner == nil)
    }
}
