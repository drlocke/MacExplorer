import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation
import Testing
@testable import ExplorerDesign

/// The requests of wave 4 round 3 to ExplorerDesign: icon loads that never keep their view
/// alive (VIEW-157), kind symbols without an image provider, Keyboard-navigation-aware focus of
/// buttons (A11Y-G047), the shared tab tokens (TAB-012, TAB-076), keyboard opening of split
/// menu buttons, and field editors that are safe while windows deallocate.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct DesignRequestsTests {
    // MARK: ItemIconView

    @Test func aLoadDoesNotKeepTheViewAlive() async throws {
        let provider = FakeImageProvider(thumbnailDelay: .seconds(30))
        weak var released: ItemIconView?
        var task: Task<Void, Never>?
        var wasLoading = false
        autoreleasepool {
            let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
            view.imageProvider = provider
            view.configure(ItemIconContent(item: TestItems.file("Photo.jpg", type: .jpeg), iconSize: 96, requestsThumbnail: true))
            released = view
            task = view.loadTask
            wasLoading = view.isLoading
        }
        #expect(wasLoading)
        #expect(released == nil, "the running thumbnail load holds the view only weakly")
        let finished = await waitUntil { task?.isCancelled == true }
        #expect(finished, "releasing the view cancels its load")
        await task?.value
    }

    @Test func leavingTheWindowStopsTheLoadAndReturningRestartsIt() async throws {
        let provider = FakeImageProvider(thumbnailDelay: .seconds(30))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        window.contentView?.addSubview(view)
        view.imageProvider = provider
        view.configure(ItemIconContent(item: TestItems.file("Photo.jpg", type: .jpeg), iconSize: 96, requestsThumbnail: true))
        let first = try #require(view.loadTask)
        #expect(view.isLoading)
        view.removeFromSuperview()
        #expect(!view.isLoading)
        #expect(first.isCancelled, "a detached layout's cells stop loading")
        await first.value
        let requests = provider.snapshot.thumbnails
        window.contentView?.addSubview(view)
        #expect(view.isLoading, "back in a window the load starts again")
        let second = try #require(view.loadTask)
        #expect(second != first)
        let restarted = await waitUntil { provider.snapshot.thumbnails > requests }
        #expect(restarted)
        view.clear()
        #expect(!view.isLoading)
        await second.value
        window.close()
    }

    @Test func withoutAProviderTheKindSymbolIsDrawn() {
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        view.configure(ItemIconContent(item: TestItems.file("Folder", kind: .folder), iconSize: 32))
        #expect(view.showsKindSymbol)
        #expect(view.displayedImage != nil)
        #expect(!view.isLoading && view.loadTask == nil)
        view.imageProvider = FakeImageProvider()
        view.configure(ItemIconContent(item: TestItems.file("Doc.pdf"), iconSize: 32))
        #expect(!view.showsKindSymbol)
        view.clear()
        #expect(!view.showsKindSymbol && view.displayedImage == nil)
    }

    // MARK: AccessibleButton focus (A11Y-G047)

    @Test func tabReachesButtonsOnlyWithKeyboardNavigation() async {
        let source = FakeAccessibilitySource()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let button = AccessibleButton(symbolName: "xmark", label: .clearSearch)
        window.contentView?.addSubview(button)
        button.environment = AccessibilityEnvironment(source: source)
        button.takesFocusWithoutKeyboardNavigation = true
        #expect(button.acceptsFirstResponder, "F6 and the arrow keys can focus it in every mode")
        source.change { $0.fullKeyboardAccessEnabled = false }
        await drainMainQueue()
        #expect(!button.isKeyboardNavigationEnabled)
        #expect(!button.canBecomeKeyView, "⇥ skips it with Keyboard navigation off")
        source.change { $0.fullKeyboardAccessEnabled = true }
        await drainMainQueue()
        #expect(button.isKeyboardNavigationEnabled)
        #expect(button.canBecomeKeyView)
        button.isEnabled = false
        #expect(!button.acceptsFirstResponder)
        window.close()
    }

    // MARK: Theme (TAB-012, TAB-076)

    @Test func tabTokensDifferFromTheChromeInEveryAppearance() {
        for kind in Theme.AppearanceKind.allCases {
            let selected = Theme.value(.tabSelectedFill, in: kind)
            let hover = Theme.value(.tabHoverFill, in: kind)
            #expect(selected.alphaComponent > hover.alphaComponent, "the active tab is stronger than a hovered one in \(kind)")
            #expect(Theme.value(.tabBorder, in: kind).alphaComponent > 0.4)
        }
        #expect(Theme.value(.tabSelectedFill, in: .lightHighContrast).alphaComponent > Theme.value(.tabSelectedFill, in: .light).alphaComponent)
        #expect(Theme.value(.tabSelectedFill, in: .dark).whiteComponentOrNil == 1)
        #expect(Theme.value(.tabSelectedFill, in: .light).whiteComponentOrNil == 0)
        #expect(Theme.customTokens.keys.contains("tabSelectedFill"))
        #expect(Theme.customTokens.keys.contains("tabHoverFill"))
    }

    // MARK: FileNameFieldEditor

    /// A window that asks for its field editor while it deallocates (what AppKit does when a
    /// window whose field was editing is released).
    final class DeallocatingWindow: NSWindow {
        nonisolated(unsafe) static var editorsAskedDuringDeinit = 0

        isolated deinit {
            _ = FileNameFieldEditor.editor(for: self)
            Self.editorsAskedDuringDeinit += 1
        }
    }

    @Test func askingForTheEditorWhileTheWindowDeallocatesIsSafe() {
        let before = DeallocatingWindow.editorsAskedDuringDeinit
        autoreleasepool {
            var window: DeallocatingWindow? = DeallocatingWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
            window?.isReleasedWhenClosed = false
            if let window { _ = FileNameFieldEditor.editor(for: window) }
            window = nil
        }
        autoreleasepool {
            var fresh: DeallocatingWindow? = DeallocatingWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
            fresh?.isReleasedWhenClosed = false
            fresh = nil
        }
        #expect(DeallocatingWindow.editorsAskedDuringDeinit == before + 2)
    }

    @Test func eachEditorClassGetsItsOwnEditorPerWindow() {
        final class AddressEditor: FileNameFieldEditor {}
        let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let plain = FileNameFieldEditor.editor(for: window)
        let address = FileNameFieldEditor.sharedEditor(for: window) { AddressEditor() }
        #expect(plain !== address)
        #expect(FileNameFieldEditor.sharedEditor(for: window) { AddressEditor() } === address)
        #expect(FileNameFieldEditor.sharedEditor(for: window) { FileNameFieldEditor() } === plain)
        #expect(address.verbatimConfigurationIssues.isEmpty, "subclasses keep the verbatim configuration")
        let other = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: true)
        other.isReleasedWhenClosed = false
        #expect(FileNameFieldEditor.editor(for: other) !== plain, "every window has its own editors")
        window.close()
        other.close()
    }
}

private extension NSColor {
    /// The white component of a grey colour, `nil` for colours without one.
    var whiteComponentOrNil: CGFloat? {
        guard let rgb = usingColorSpace(.sRGB), abs(rgb.redComponent - rgb.greenComponent) < 0.001, abs(rgb.greenComponent - rgb.blueComponent) < 0.001 else {
            return nil
        }
        return rgb.redComponent
    }
}
