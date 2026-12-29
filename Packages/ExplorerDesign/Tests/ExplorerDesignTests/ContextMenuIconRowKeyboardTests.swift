import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// CMD-246: the keys of the icon row while the menu tracks. The row is AppKit's palette menu
/// (`NSMenu.presentationStyle = .palette`); the tests run the real tracking loop with queued key
/// events (the menu shows for a moment and closes itself after 3 s at the latest).
///
/// The tracking loop drains the main queue, so the suite runs alone among the bundle's gated
/// suites (``LimitedConcurrencyTrait/exclusive``): no other test can order a window front or
/// consume the queued keys while the menu tracks. A tracking loop that the system ended before it
/// read every queued key (another app activated) is detected by the keys left in the queue and
/// run once more; the expectations always apply to a run that read all of its keys.
@Suite(.serialized, .exclusive, .timeLimit(.minutes(1)))
@MainActor
struct ContextMenuIconRowKeyboardTests {
    final class Recorder: NSObject, NSMenuDelegate {
        var highlighted: [String] = []
        func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
            highlighted.append(item?.identifier?.rawValue ?? item?.title ?? "-")
        }
    }

    private func key(_ keyCode: UInt16, _ characters: String) -> [NSEvent] {
        [NSEvent.EventType.keyDown, .keyUp].compactMap { type in
            NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                             characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)
        }
    }

    /// Removes the key events still queued for the application; the number of key presses among
    /// them (the release of the key that closed the menu may stay behind, it is no unread key).
    @discardableResult
    private func drainKeyEvents() -> Int {
        var presses = 0
        while let event = NSApp.nextEvent(matching: [.keyDown, .keyUp], until: .distantPast, inMode: .default, dequeue: true) {
            if event.type == .keyDown { presses += 1 }
        }
        return presses
    }

    /// Opens the menu of a file with the icon row, types `keys` while it tracks and returns the
    /// commands performed and the highlighted items. A run whose tracking ended before it read
    /// every key (the system closed the menu) is repeated once.
    private func track(_ keys: [(UInt16, String)]) -> (performed: [CommandID], highlighted: [String]) {
        _ = NSApplication.shared
        drainKeyEvents()
        let first = trackOnce(keys)
        guard first.unreadKeys > 0 else { return (first.performed, first.highlighted) }
        let second = trackOnce(keys)
        #expect(second.unreadKeys == 0, "the menu stopped tracking before it read every key twice")
        return (second.performed, second.highlighted)
    }

    private func trackOnce(_ keys: [(UInt16, String)]) -> (performed: [CommandID], highlighted: [String], unreadKeys: Int) {
        let source = FakeCommandSource()
        var sections = ContextMenuDynamicSections()
        sections.share = { _ in [] }
        let builder = ContextMenuBuilder(configuration: .init(options: ContextMenuLayout.Options(clipboardCommands: .iconRow),
                                                              shortcut: { ContextMenuBuilderTests.resolver.displayedShortcut(for: $0) }))
        let menu = builder.makeMenu(for: ContextMenuTarget(kind: .file), commands: source, sections: sections)
        let recorder = Recorder()
        menu.delegate = recorder
        ContextMenuBuilder.iconRowItem(in: menu)?.submenu?.delegate = recorder
        for (code, characters) in keys {
            for event in key(code, characters) { NSApp.postEvent(event, atStart: false) }
        }
        // A bound: the menu closes after 3 s whatever happens.
        menu.perform(#selector(NSMenu.cancelTracking), with: nil, afterDelay: 3, inModes: [.common, .eventTracking])
        // A pointer that rests on the menu highlights the item below it: open the menu beside it.
        let pointer = NSEvent.mouseLocation.x
        menu.popUp(positioning: nil, at: NSPoint(x: pointer < 800 ? pointer + 100 : 100, y: 700), in: nil)
        NSObject.cancelPreviousPerformRequests(withTarget: menu)
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        return (source.performedCommands, recorder.highlighted, drainKeyEvents())
    }

    private static let down: (UInt16, String) = (0x7D, "\u{F701}")
    private static let up: (UInt16, String) = (0x7E, "\u{F700}")
    private static let right: (UInt16, String) = (0x7C, "\u{F703}")
    private static let left: (UInt16, String) = (0x7B, "\u{F702}")
    private static let returnKey: (UInt16, String) = (0x24, "\r")
    private static let space: (UInt16, String) = (0x31, " ")
    private static let rowCommands: Set<String> = ["edit.cut", "edit.copy", "file.rename", "share.share", "file.moveToTrash"]

    @Test func leftAndRightMoveBetweenTheButtonsAndReturnActivates() {
        let result = track([Self.down, Self.right, Self.right, Self.left, Self.returnKey])
        #expect(result.performed == [.editCopy])
        let buttons = result.highlighted.filter { Self.rowCommands.contains($0) }
        #expect(buttons == ["edit.cut", "edit.copy", "file.rename", "edit.copy"])
    }

    @Test func spaceActivatesTheHighlightedButton() {
        let result = track([Self.down, Self.right, Self.right, Self.space])
        #expect(result.performed == [.fileRename])
    }

    @Test func downLeavesTheRowForTheMenuItemsBelow() throws {
        let result = track([Self.down, Self.right, Self.down, Self.returnKey])
        let performed = try #require(result.performed.first)
        #expect(result.performed.count == 1)
        #expect(!Self.rowCommands.contains(performed.rawValue))
        #expect(result.highlighted.last.map { !Self.rowCommands.contains($0) } == true)
    }

    @Test func upLeavesTheRow() {
        let result = track([Self.down, Self.right, Self.up])
        #expect(result.performed.isEmpty)
        let lastButton = result.highlighted.lastIndex { Self.rowCommands.contains($0) }
        #expect(lastButton.map { $0 < result.highlighted.count - 1 } == true)
        #expect(result.highlighted.last.map { !Self.rowCommands.contains($0) } == true)
    }
}
