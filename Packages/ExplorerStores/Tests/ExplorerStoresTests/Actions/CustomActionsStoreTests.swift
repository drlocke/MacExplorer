import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerStores

/// `CustomActionsStore` and `CustomAction` (CMD-195, MAC-G075, D-30).
@Suite(.timeLimit(.minutes(3)))
struct CustomActionsStoreTests {
    private func action(targets: CustomAction.Targets = [.files], types: [String] = [], command: CustomAction.Command = .shell(template: "echo %F")) -> CustomAction {
        CustomAction(name: "Test", targets: targets, contentTypes: types, command: command, dateAdded: Date(timeIntervalSinceReferenceDate: 0))
    }

    @Test func shellTemplatesQuoteEverySubstitutedPath() {
        let action = action(command: .shell(template: "code %P && ls %F %D 100%% %X %"))
        let selection = [URL(fileURLWithPath: "/Users/alex/My File.txt"), URL(fileURLWithPath: "/Users/alex/it's.txt")]
        let line = action.commandLine(selection: selection, currentFolder: URL(fileURLWithPath: "/Users/alex/Current Folder"))
        #expect(line == #"code '/Users/alex/My File.txt' && ls '/Users/alex/My File.txt' '/Users/alex/it'\''s.txt' '/Users/alex/Current Folder' 100% %X %"#)
        let invocation = action.invocation(selection: selection, currentFolder: URL(fileURLWithPath: "/tmp"))
        #expect(invocation?.executable.path == "/bin/zsh")
        #expect(invocation?.arguments.first == "-lc")
        #expect(invocation?.workingDirectory.path == "/tmp")
        #expect(self.action(command: .openWithApplication(bundleIdentifier: "com.apple.TextEdit")).commandLine(selection: selection, currentFolder: URL(fileURLWithPath: "/")) == nil)
    }

    @Test func filtersHideActionsThatDoNotMatch() {
        let images = action(targets: [.files], types: ["public.image"])
        #expect(images.applies(to: .selection(contentTypes: [.png, .jpeg], containsFolders: false, containsFiles: true)))
        #expect(!images.applies(to: .selection(contentTypes: [.png, .plainText], containsFolders: false, containsFiles: true)))
        #expect(!images.applies(to: .selection(contentTypes: [.folder], containsFolders: true, containsFiles: false)))
        #expect(!images.applies(to: .background))
        let anything = action(targets: .all)
        #expect(anything.applies(to: .background))
        #expect(anything.applies(to: .selection(contentTypes: [.folder, .pdf], containsFolders: true, containsFiles: true)))
        let folders = action(targets: [.folders])
        #expect(!folders.applies(to: .selection(contentTypes: [.pdf], containsFolders: false, containsFiles: true)))
    }

    @Test func actionsPersistAndCanBeEditedReorderedRemovedAndRestored() throws {
        let fixture = try StoreFixture()
        do {
            let store = CustomActionsStore.openSynchronously(fixture.environment)
            let first = store.add(name: "Open in Code", symbolName: "chevron.left.forwardslash.chevron.right", targets: [.files, .folders], command: .openWithApplication(bundleIdentifier: "com.microsoft.VSCode"))
            store.add(name: "Git Bash Here", targets: [.background], command: .shell(template: "cd %D && git status"))
            store.move(from: 1, to: 0)
            let removed = try #require(store.remove(first.id))
            store.restore(removed)
            store.setShortcutEnabled(true, name: "Resize Images")
            store.setShortcutEnabled(true, name: "Resize Images")
            store.flushSynchronously()
        }
        let store = CustomActionsStore.openSynchronously(fixture.environment)
        #expect(store.actions.map(\.name) == ["Git Bash Here", "Open in Code"])
        #expect(store.enabledShortcuts == ["Resize Images"])
        #expect(store.offeredActions(for: .background).map(\.name) == ["Git Bash Here"])
        var edited = try #require(store.actions.first)
        edited.name = "Git Status"
        store.update(edited)
        #expect(store.actions.first?.name == "Git Status")
        store.setEnabled(false, for: edited.id)
        #expect(store.offeredActions(for: .background).isEmpty)
        store.setShortcutEnabled(false, name: "Resize Images")
        #expect(store.enabledShortcuts.isEmpty)
    }

    @Test func importedActionsStayDisabledUntilApproved() throws {
        let fixture = try StoreFixture()
        let store = CustomActionsStore.openSynchronously(fixture.environment)
        let dangerous = action(targets: .all, command: .shell(template: "rm -rf %F"))
        let imported = store.importActions([dangerous], replacing: false)
        #expect(imported.count == 1)
        #expect(imported[0].id != dangerous.id)
        #expect(store.actionsAwaitingApproval.count == 1)
        #expect(store.offeredActions(for: .background).isEmpty)
        store.setEnabled(true, for: imported[0].id)
        #expect(store.offeredActions(for: .background).isEmpty)
        store.approve(imported[0].id)
        #expect(store.offeredActions(for: .background).count == 1)
        #expect(store.actionsAwaitingApproval.isEmpty)
        store.importActions([dangerous], replacing: true)
        #expect(store.actions.count == 1)
        #expect(store.actionsAwaitingApproval.count == 1)
    }

    @Test func corruptFileGivesNoActions() throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.customActions, #"{"version": 1, "actions": [{"name": "broken"}]}"#)
        let store = CustomActionsStore.openSynchronously(fixture.environment)
        #expect(store.actions.isEmpty)
    }

    @Test func changesAndReset() async throws {
        let fixture = try StoreFixture()
        let store = CustomActionsStore.openSynchronously(fixture.environment)
        let recorder = StreamRecorder(store.changes())
        store.add(name: "X", command: .shell(template: "true"))
        try await eventually { recorder.elements.last?.actions.count == 1 }
        store.flushSynchronously()
        store.reset()
        #expect(store.actions.isEmpty)
        #expect(!fixture.storeFileExists(StoreFileName.customActions))
    }
}
