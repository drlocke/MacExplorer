import AppKit
import ExplorerBrowserUI
import ExplorerChromeUI
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

/// Virtual key codes of the US layout used by the end-to-end tests.
enum KeyCode {
    static let a: UInt16 = 0
    static let c: UInt16 = 8
    static let f: UInt16 = 3
    static let i: UInt16 = 34
    static let l: UInt16 = 37
    static let n: UInt16 = 45
    static let p: UInt16 = 35
    static let r: UInt16 = 15
    static let t: UInt16 = 17
    static let v: UInt16 = 9
    static let w: UInt16 = 13
    static let x: UInt16 = 7
    static let y: UInt16 = 16
    static let z: UInt16 = 6
    static let one: UInt16 = 18
    static let two: UInt16 = 19
    static let five: UInt16 = 23
    static let six: UInt16 = 22
    static let leftBracket: UInt16 = 33
    static let rightBracket: UInt16 = 30
    static let delete: UInt16 = 51
    static let forwardDelete: UInt16 = 117
    static let escape: UInt16 = 53
    static let returnKey: UInt16 = 36
    static let space: UInt16 = 49
    static let upArrow: UInt16 = 126
    static let downArrow: UInt16 = 125
    static let f2: UInt16 = 120
}

/// The characters AppKit reports for special keys.
enum KeyCharacters {
    static let delete = "\u{7F}"
    static let forwardDelete = String(UnicodeScalar(UInt16(NSDeleteFunctionKey)).map(Character.init) ?? " ")
    static let escape = "\u{1B}"
    static let returnKey = "\r"
    static let upArrow = String(UnicodeScalar(UInt16(NSUpArrowFunctionKey)).map(Character.init) ?? " ")
    static let downArrow = String(UnicodeScalar(UInt16(NSDownArrowFunctionKey)).map(Character.init) ?? " ")
    static let f2 = String(UnicodeScalar(UInt16(NSF2FunctionKey)).map(Character.init) ?? " ")
}

extension MachineLoad {
    /// A UI deadline stretched by the machine's load. `make test` runs every package's tests
    /// next to the hosted app tests; a deadline that holds on an idle machine then expires while
    /// the main thread waits for a core. `base` is multiplied by the 1-minute load average per
    /// performance core, at least 1 and at most `maximumFactor`. Polling still ends as soon as
    /// the condition holds, so only a failing wait takes longer.
    static func patient(_ base: Duration, maximumFactor: Double = 6) -> Duration {
        base * min(max(oneMinute / Double(performanceCores), 1), maximumFactor)
    }
}

/// Whether the window server shows and orders the test host's windows.
///
/// While another app is frontmost and in use, macOS's cooperative activation never activates the
/// test host: its windows are not on the active Space and `NSApp.orderedWindows` keeps their
/// creation order whatever `orderFront` does (seen on 2026-11-03, INSIGHTS "Hosted tests that need
/// the key window or AppKit's window order"). Tests that route to the front window then name it
/// through the Model's `OpenRequestRouter.frontmostWindowOnActiveSpace` hook; checks of AppKit's
/// own window order are recorded as known issues, because that order cannot be observed.
enum WindowServer {
    /// Whether every one of `windows` is on the active Space (the window server shows them).
    static func shows(_ windows: [NSWindow]) -> Bool {
        !windows.isEmpty && windows.allSatisfy { $0.isVisible && $0.isOnActiveSpace }
    }

    /// The comment of a window-order check that cannot be observed.
    static let unobservableOrder: Comment = "the window server does not order the test host's windows (another app is frontmost)"
}

extension AppTestFixture {
    /// Makes `window` the front window the open router routes to: AppKit's when the window
    /// server shows the host's windows, otherwise named through the Model's hook (``WindowServer``).
    func makeFront(_ window: WindowModel) throws {
        try makeKey(window)
        let nsWindow = try #require(try assembly(of: window).window)
        guard !WindowServer.shows([nsWindow]) else { return }
        app.openRouter.frontmostWindowOnActiveSpace = { [weak window] in window }
    }

    /// Serves this environment from the app delegate and installs its menu bar, so key
    /// equivalents sent through `NSApp.sendEvent` reach the real menu items and the responder
    /// chain's fallbacks.
    func prepareKeyboard() throws {
        try adoptInDelegate()
        installMainMenu()
    }

    /// Opens a window at a folder, makes it key and returns its active tab.
    func openKeyWindow(at url: URL) async throws -> (window: WindowModel, tab: TabModel) {
        let window = try await openWindow(at: url)
        try makeKey(window)
        return (window, try #require(window.activeTab))
    }

    /// Presses a menu key equivalent in a window and waits for the dispatched command. With ⇧ a
    /// letter is sent as the capital a keyboard produces (`charactersIgnoringModifiers` keeps
    /// ⇧), so ⇧⌘T is not taken for ⌘T.
    func press(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], in window: WindowModel) async throws {
        try makeKey(window)
        let typed = modifiers.contains(.shift) && characters.count == 1 && characters.first?.isLetter == true ? characters.uppercased() : characters
        try sendKey(typed, keyCode: keyCode, modifiers: modifiers, to: window)
        await waitForDispatch()
        await settle(20)
    }

    /// Sends a key press to a window's first responder (keys the views handle themselves: ⎋,
    /// ⌦, arrows, Space, ↩ …) through `NSWindow.sendEvent`, which delivers it even while the
    /// test host is not the active app.
    func pressInWindow(_ characters: String, keyCode: UInt16, modifiers: NSEvent.ModifierFlags = [], in window: WindowModel) throws {
        let nsWindow = try #require(try assembly(of: window).window)
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let event = try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: nsWindow.windowNumber, context: nil, characters: characters,
                                                      charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
            nsWindow.sendEvent(event)
        }
    }

    /// Makes the item list of a tab the first responder of its window.
    func focusItemList(of tab: TabModel) async throws {
        let browser = try #require(tab.browserView)
        browser.focusItemList()
        await settle(20)
    }

    /// Selects items of a tab by URL (after the listing contains them).
    func select(_ urls: [URL], in tab: TabModel) async throws {
        let ids = urls.map { ItemID(url: $0) }
        try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(5)), "the items are listed") {
            let snapshot = tab.contents.snapshot
            return ids.allSatisfy(snapshot.contains)
        }
        tab.selection.setSelection(ids)
    }

    /// Waits until the tab's layout shows rows for these items. The contents list an item
    /// before the layout realizes its row, and a rename begun before that waits for the row only
    /// a short while (BrowserViewController's pending-rename retries), which a busy machine can
    /// outlast.
    func waitUntilShown(_ urls: [URL], in tab: TabModel) async throws {
        let ids = urls.map { ItemID(url: $0) }
        try await eventuallyOnMain(timeout: MachineLoad.patient(.seconds(5)), "the rows are shown") {
            let visible = Set(tab.browserView?.visibleItemIDs ?? [])
            return ids.allSatisfy(visible.contains)
        }
    }

    /// Waits until the inline rename editor of a window is open (its field editor is the first
    /// responder), with the deadline stretched by the machine's load.
    func waitForInlineEditor(in window: WindowModel, timeout: Duration = .seconds(5)) async throws {
        try await eventuallyOnMain(timeout: MachineLoad.patient(timeout), "the inline editor opens") {
            (try? self.assembly(of: window).window?.firstResponder as? NSTextView)?.isFieldEditor == true
        }
    }

    /// The names in a folder on disk, sorted.
    func namesOnDisk(in folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    /// Waits until a folder on disk has exactly these names.
    func waitForNames(_ names: [String], in folder: URL, timeout: Duration = .seconds(10)) async throws {
        try await eventuallyOnMain(timeout: timeout, "\(folder.lastPathComponent) contains \(names)") { self.namesOnDisk(in: folder) == names.sorted() }
    }

    /// Waits until the model has no running file operations.
    func waitForOperations(timeout: Duration = .seconds(10)) async throws {
        try await eventuallyOnMain(timeout: timeout, "file operations finish") { !self.app.operations.hasActiveJobs }
    }

    /// The field editor of a window while a text field edits.
    func fieldEditor(of window: WindowModel) throws -> NSTextView {
        let nsWindow = try #require(try assembly(of: window).window)
        let editor = try #require(nsWindow.firstResponder as? NSTextView)
        #expect(editor.isFieldEditor)
        return editor
    }

    /// Replaces the text of the editing field and commits it with ↩.
    func typeAndCommit(_ text: String, in window: WindowModel) throws {
        let editor = try fieldEditor(of: window)
        editor.selectAll(nil)
        editor.insertText(text, replacementRange: editor.selectedRange())
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
    }

    /// Writes a PNG picture of `width` × `height` pixels.
    @discardableResult
    func picture(_ relativePath: String, width: Int = 64, height: Int = 48) throws -> URL {
        let url = home.appending(path: relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SnapshotFixture.writePicture(to: url, colors: (.systemBlue, .systemOrange))
        return url
    }

    /// Writes a one-page PDF.
    @discardableResult
    func pdf(_ relativePath: String, text: String = "MacExplorer") throws -> URL {
        let url = home.appending(path: relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var box = CGRect(x: 0, y: 0, width: 300, height: 200)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        context.beginPDFPage(nil)
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        (text as NSString).draw(at: NSPoint(x: 40, y: 100), withAttributes: [.font: NSFont.systemFont(ofSize: 24)])
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
        return url
    }

    /// Zips files of a folder with `ditto` into an archive next to it.
    @discardableResult
    func zip(_ folder: URL, to archive: URL) throws -> URL {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", folder.path, archive.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return archive
    }
}

/// The accessibility labels below a view (breadcrumb segments, buttons, rows), depth first.
@MainActor
func accessibilityLabels(in element: Any, depth: Int = 0) -> [String] {
    guard depth < 12 else { return [] }
    var labels: [String] = []
    if let object = element as? NSObject, object.responds(to: #selector(NSAccessibilityProtocol.accessibilityLabel)) {
        if let view = element as? NSView, view.isHidden { return [] }
        if let label = (object as? any NSAccessibilityProtocol)?.accessibilityLabel(), !label.isEmpty { labels.append(label) }
        let children = (object as? any NSAccessibilityProtocol)?.accessibilityChildren() ?? []
        for child in children { labels += accessibilityLabels(in: child, depth: depth + 1) }
    }
    return labels
}

/// Runs a started child process to its end within `timeout`: a child still running then is
/// terminated (SIGTERM, then SIGKILL after 5 s) and reaped, so `terminationStatus` is never read
/// while it runs (Foundation raises an exception that ends the test host). Returns the exit
/// status, or `nil` when the child had to be stopped.
@discardableResult
func awaitChildExit(_ process: Process, timeout: Duration = .seconds(90)) async -> Int32? {
    let deadline = ContinuousClock.now.advanced(by: timeout)
    while process.isRunning, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
    guard process.isRunning else { return process.terminationStatus }
    process.terminate()
    let grace = ContinuousClock.now.advanced(by: .seconds(5))
    while process.isRunning, ContinuousClock.now < grace { try? await Task.sleep(for: .milliseconds(50)) }
    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    let reaped = ContinuousClock.now.advanced(by: .seconds(5))
    while process.isRunning, ContinuousClock.now < reaped { try? await Task.sleep(for: .milliseconds(50)) }
    Issue.record("the child process \(process.executableURL?.lastPathComponent ?? "?") \(process.arguments ?? []) did not end within \(timeout)")
    return nil
}
