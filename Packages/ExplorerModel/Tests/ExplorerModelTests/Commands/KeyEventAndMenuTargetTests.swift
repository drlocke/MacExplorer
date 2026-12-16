import AppKit
import Carbon.HIToolbox
import ExplorerCore
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// KeyChord(keyEvent:) (MENUS-G13), count titles per surface (CMD-190) and the shared
/// context-menu target kinds (Appendix A §5).
@MainActor
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency) struct KeyEventAndMenuTargetTests {
    private func event(_ keyCode: Int, characters: String = "", flags: NSEvent.ModifierFlags = [], type: NSEvent.EventType = .keyDown) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(keyCode)))
    }

    @Test func namedKeysComeFromTheirKeyCodes() throws {
        #expect(KeyChord(keyEvent: try event(kVK_Return, characters: "\r")) == KeyChord(.return, []))
        #expect(KeyChord(keyEvent: try event(kVK_ANSI_KeypadEnter, characters: "\u{3}")) == KeyChord(.enter, []))
        #expect(KeyChord(keyEvent: try event(kVK_F5, characters: "\u{F708}", flags: [.function])) == KeyChord(.function(5), []))
        #expect(KeyChord(keyEvent: try event(kVK_UpArrow, characters: "\u{F700}", flags: [.command, .numericPad, .function])) == KeyChord(.upArrow, [.command]),
                "the arrow keys carry the keypad flag; it is not a keypad key")
        #expect(KeyChord(keyEvent: try event(kVK_ANSI_KeypadPlus, characters: "+", flags: [.numericPad])) == KeyChord(.keypad(.plus), []))
        #expect(KeyChord(keyEvent: try event(kVK_ANSI_Keypad7, characters: "7", flags: [.numericPad])) == KeyChord(.keypad(.digit(7)), []))
        #expect(KeyChord(keyEvent: try event(0x6E)) == KeyChord(.menu, []))
        #expect(KeyChord(keyEvent: try event(kVK_Tab, characters: "\u{19}", flags: [.shift])) == KeyChord(.tab, [.shift]))
    }

    @Test func characterKeysUseTheUnmodifiedCharacterLowercased() throws {
        #expect(KeyChord(keyEvent: try event(kVK_ANSI_R, characters: "R", flags: [.command, .shift])) == KeyChord("r", [.command, .shift]))
        #expect(KeyChord(keyEvent: try event(kVK_ANSI_Comma, characters: ",", flags: [.command, .capsLock])) == KeyChord(",", [.command]),
                "Caps Lock is not part of a chord")
        #expect(KeyChord(keyEvent: try event(kVK_ANSI_A, characters: "é")) == nil, "non-ASCII characters have no chord")
        #expect(KeyChord(keyEvent: try event(kVK_ANSI_A, characters: "")) == nil, "dead keys have no chord")
        #expect(KeyChord(keyEvent: try event(kVK_ANSI_A, characters: "a", type: .keyUp)) == KeyChord("a", []))
        let mouse = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                    eventNumber: 0, clickCount: 1, pressure: 1))
        #expect(KeyChord(keyEvent: mouse) == nil)
        #expect(KeyChord.modifiers(of: [.control, .option, .function]) == [.control, .option])
    }

    @Test func theRegistryResolvesKeyEvents() async throws {
        let fixture = try await ModelFixture.make()
        let registry = fixture.app.keyBindings
        #expect(registry.command(for: try event(kVK_ANSI_R, characters: "r", flags: [.command]), focus: .itemList) == .viewRefresh)
        #expect(registry.command(for: try event(kVK_ANSI_A, characters: ""), focus: .itemList) == nil)
    }

    @Test func countTitlesAppearInMenusOnly() {
        #expect(CommandDispatcher.showsCountTitles(on: .contextMenu))
        #expect(CommandDispatcher.showsCountTitles(on: .menuBar))
        #expect(CommandDispatcher.showsCountTitles(on: .dockMenu))
        #expect(!CommandDispatcher.showsCountTitles(on: .commandBar))
        #expect(!CommandDispatcher.showsCountTitles(on: .keyboard))
        #expect(!CommandDispatcher.showsCountTitles(on: .pane))
    }

    // MARK: Target kinds

    @Test func itemKindsGiveTheirMenus() {
        let file = FileItem.file("/data/a.txt")
        let folder = FileItem.folder("/data/Folder")
        let image = FileItem(url: URL(filePath: "/data/p.jpg"), kind: .file, contentType: .jpeg, typeDescription: "JPEG")
        let dmg = FileItem.file("/data/Setup.dmg")
        let zip = FileItem.file("/data/a.zip")
        let app = FileItem(url: URL(filePath: "/Applications/Tool.app", directoryHint: .isDirectory), kind: .package, typeDescription: "App")
        let alias = FileItem.file("/data/link", kind: .alias)
        let entry = FileItem.file("/data/a.zip/x.txt", kind: .archiveEntry)
        let folderLocation = Location.folderLocation(URL(filePath: "/data", directoryHint: .isDirectory))
        #expect(MenuTargets.kind(for: [file], in: folderLocation) == .file)
        #expect(MenuTargets.kind(for: [folder], in: folderLocation) == .folder)
        #expect(MenuTargets.kind(for: [image], in: folderLocation) == .image)
        #expect(MenuTargets.kind(for: [dmg], in: folderLocation) == .diskImage)
        // CMD-282, DEV-034: Windows virtual disks get the disk-image menu (Mount, disabled with
        // its tooltip where macOS cannot mount them).
        #expect(MenuTargets.kind(for: [FileItem.file("/data/Windows.vhdx")], in: folderLocation) == .diskImage)
        #expect(MenuTargets.kind(for: [FileItem.file("/data/Fixed.VHD")], in: folderLocation) == .diskImage)
        #expect(MenuTargets.kind(for: [zip], in: folderLocation) == .archive)
        #expect(MenuTargets.kind(for: [app], in: folderLocation) == .application)
        #expect(MenuTargets.kind(for: [alias], in: folderLocation) == .alias)
        #expect(MenuTargets.kind(for: [entry], in: folderLocation) == .archiveEntry)
        #expect(MenuTargets.kind(for: [file, folder], in: folderLocation) == .multipleItems)
        #expect(MenuTargets.kind(for: [file], in: .trash) == .trashItem)
        #expect(MenuTargets.kind(for: [], in: .trash) == .trashBackground)
        #expect(MenuTargets.kind(for: [image], in: .gallery) == .galleryItem)
        #expect(MenuTargets.kind(for: [], in: folderLocation) == .folderBackground)
        #expect(MenuTargets.kind(for: [], in: .search(SearchRequest(query: "x", scope: folderLocation))) == .searchResultsBackground)
        #expect(MenuTargets.kind(for: [], in: .home) == .homeBackground)
        #expect(MenuTargets.kind(for: [], in: .thisMac) == .thisMacBackground)
        #expect(MenuTargets.kind(for: [], in: .network) == .networkBackground)
        #expect(MenuTargets.kind(for: [], in: .tag(TagRef(name: "Red", color: .red))) == .tagViewBackground)
    }

    @Test func volumeItemsAreClassifiedByTheirVolume() async throws {
        let fixture = try await ModelFixture.make()
        let volume = FileItem(url: URL(filePath: "/Volumes/Stick", directoryHint: .isDirectory), kind: .volume, typeDescription: "Volume")
        #expect(MenuTargets.kind(for: [volume], in: .thisMac) { _ in .removable } == .removableVolume)
        #expect(MenuTargets.kind(for: [volume], in: .thisMac) { _ in .network } == .networkVolume)
        #expect(MenuTargets.kind(for: [volume], in: .thisMac) == .internalVolume)
        #expect(MenuTargets.volumeKind(of: nil) == .internal)
        #expect(fixture.app.contextMenuTargetKind(for: [volume], in: .thisMac) == .internalVolume, "an unknown volume counts as internal")
    }
}
