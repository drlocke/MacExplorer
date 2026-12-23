import AppKit
import AVKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import PDFKit
import Quartz
import Testing
import UniformTypeIdentifiers
import WebKit
@testable import ExplorerPreview

/// A11Y-G049: no keyboard traps. With focus inside each preview type (HTML, PDF, text, image,
/// video, Quick Look, 3D model), F6 and ⇧F6 move focus out of the pane, because the pane hands them to
/// the menu's Move Focus to Next/Previous Pane items before the embedded view sees them.
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct PreviewKeyboardTrapTests {
    /// A stand-in for the item list next to the pane.
    final class FocusTarget: NSView {
        override var acceptsFirstResponder: Bool { true }
    }

    /// A window with the item-list stand-in and the pane side by side, and a menu with the
    /// F6 / ⇧F6 items the app's Window menu has; their actions move focus to the item list.
    struct Fixture {
        let pane: PreviewPaneViewController
        let window: NSWindow
        let itemList: FocusTarget
        let next: MenuActionRecorder
        let previous: MenuActionRecorder
        let menu: NSMenu
    }

    static func fixture() -> Fixture {
        let (registry, _, _) = Registries.standard()
        let pane = PreviewPaneViewController(registry: registry, conditions: .testing())
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        let window = NSWindow(contentRect: container.frame, styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = container
        let itemList = FocusTarget(frame: NSRect(x: 0, y: 0, width: 300, height: 600))
        container.addSubview(itemList)
        pane.view.frame = NSRect(x: 300, y: 0, width: 600, height: 600)
        container.addSubview(pane.view)
        let next = MenuActionRecorder()
        let previous = MenuActionRecorder()
        next.onRecord = { [weak window, weak itemList] in window?.makeFirstResponder(itemList) }
        previous.onRecord = { [weak window, weak itemList] in window?.makeFirstResponder(itemList) }
        let f6 = String(UnicodeScalar(UInt32(NSF6FunctionKey))!)
        let menu = NSMenu(title: "Window")
        let nextItem = NSMenuItem(title: "Move Focus to Next Pane", action: #selector(MenuActionRecorder.record(_:)), keyEquivalent: f6)
        nextItem.keyEquivalentModifierMask = []
        nextItem.target = next
        let previousItem = NSMenuItem(title: "Move Focus to Previous Pane", action: #selector(MenuActionRecorder.record(_:)), keyEquivalent: f6)
        previousItem.keyEquivalentModifierMask = [.shift]
        previousItem.target = previous
        menu.addItem(nextItem)
        menu.addItem(previousItem)
        pane.focusCommandMenu = { menu }
        return Fixture(pane: pane, window: window, itemList: itemList, next: next, previous: previous, menu: menu)
    }

    /// F6 (or ⇧F6) as the keyboard sends it.
    static func f6(shift: Bool, window: NSWindow) -> NSEvent {
        let f6 = String(UnicodeScalar(UInt32(NSF6FunctionKey))!)
        return ViewTesting.key(97, characters: f6, modifiers: shift ? [.function, .shift] : [.function], window: window)
    }

    enum Kind: String, CaseIterable, Sendable {
        case html, pdf, text, image, video, quickLook, model
    }

    /// The fixture file of a preview kind.
    static func file(_ kind: Kind, in folder: TemporaryDirectory) async throws -> URL {
        switch kind {
        case .html:
            return try folder.createFile("page.html", contents: "<html><body><h1>Fixture</h1><p><a href='#a'>Link</a></p></body></html>")
        case .pdf:
            return try Fixtures.writePDF(to: folder.url("doc.pdf"), pages: 2)
        case .text:
            return try folder.createFile("notes.txt", contents: (1...50).map { "Line \($0)" }.joined(separator: "\n"))
        case .image:
            return try Fixtures.writeImage(to: folder.url("photo.png"), width: 200, height: 150)
        case .video:
            return try await MediaFixtures.writeMovie(to: folder.url("clip.mov"), seconds: 1)
        case .quickLook:
            return try FormatFixtures.writeDOCX(to: folder.url("report.docx"))
        case .model:
            return try ModelFixtures.writeBox3MF(to: folder.url("box.3mf"), in: folder)
        }
    }

    /// The embedded view that must not trap the keys.
    static func embeddedView(_ kind: Kind, in content: PreviewContentViewController) -> NSView? {
        let root = content.view
        switch kind {
        case .html: return ViewTesting.subviews(of: WKWebView.self, in: root).first
        case .pdf: return ViewTesting.subviews(of: PDFView.self, in: root).first
        case .text: return ViewTesting.subviews(of: NSTextView.self, in: root).first
        case .image, .model: return content.preferredFocusView
        case .video: return ViewTesting.subviews(of: AVPlayerView.self, in: root).first
        case .quickLook: return ViewTesting.subviews(of: QLPreviewView.self, in: root).first
        }
    }

    @Test(arguments: Kind.allCases)
    func f6AndShiftF6LeaveEveryPreviewType(kind: Kind) async throws {
        let folder = try TemporaryDirectory()
        let fixture = Self.fixture()
        let pane = fixture.pane
        let url = try await Self.file(kind, in: folder)
        pane.show(.single(await PreviewItem.file(url)))
        await pane.waitForRender()
        let content = try #require(pane.contentController, "\(kind): the \(kind.rawValue) preview renders (state \(pane.state.name))")
        let embedded = try #require(Self.embeddedView(kind, in: content), "\(kind): the embedded view exists")

        for shift in [false, true] {
            #expect(pane.focusContent(), "\(kind): focus moves into the preview")
            #expect(pane.hasFocus)
            if let responder = fixture.window.firstResponder as? NSView {
                #expect(responder === embedded || responder.isDescendant(of: embedded) || embedded.isDescendant(of: responder),
                        "\(kind): focus is inside the embedded view")
            }
            let event = Self.f6(shift: shift, window: fixture.window)
            #expect(pane.handleKey(event) == nil, "\(kind): \(shift ? "⇧F6" : "F6") is consumed before the embedded view sees it")
            #expect(!pane.hasFocus, "\(kind): \(shift ? "⇧F6" : "F6") moves focus out of the pane")
            #expect(fixture.window.firstResponder === fixture.itemList)
        }
        #expect(fixture.next.count == 1 && fixture.previous.count == 1)
        pane.clear()
    }

    @Test func otherKeysStayWithTheEmbeddedView() async throws {
        // Only F6/⇧F6 (and ⎋, Space) are taken: arrows and letters reach the content.
        let folder = try TemporaryDirectory()
        let fixture = Self.fixture()
        fixture.pane.show(.single(await PreviewItem.file(try await Self.file(.text, in: folder))))
        await fixture.pane.waitForRender()
        #expect(fixture.pane.focusContent())
        #expect(fixture.pane.handleKey(ViewTesting.key(125, characters: String(UnicodeScalar(UInt32(NSDownArrowFunctionKey))!), window: fixture.window)) != nil)
        #expect(fixture.pane.handleKey(ViewTesting.key(0, characters: "a", window: fixture.window)) != nil)
        #expect(fixture.pane.hasFocus)
        #expect(fixture.next.count == 0 && fixture.previous.count == 0)
    }
}
