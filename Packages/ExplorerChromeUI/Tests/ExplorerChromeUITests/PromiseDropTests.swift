import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// OPS-007: a file-promise drop (Mail attachments, Photos) on a chrome target reads the drop
/// inside `performDragOperation` with the target folder, so the promised files are received
/// into a staging folder on that folder's volume and the move into it is a rename.
@MainActor
@Suite(.limitedConcurrency, .timeLimit(.minutes(2))) struct PromiseDropTests {
    /// A promise source like Mail or Photos.
    private nonisolated final class PromiseSource: NSObject, NSFilePromiseProviderDelegate, @unchecked Sendable {
        // @unchecked: stateless; AppKit calls the delegate on its queues.
        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String { "Invoice.pdf" }

        func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping ((any Error)?) -> Void) {
            completionHandler(nil)
        }
    }

    /// Records where the promises are received; the test ends each reception.
    private final class RecordingStaging: FilePromiseStaging {
        private(set) var destinations: [URL?] = []
        private(set) var receptions: [FilePromiseReception] = []

        func begin(_ receivers: [NSFilePromiseReceiver], destination: URL?) throws(ExplorerError) -> FilePromiseReception {
            destinations.append(destination)
            let reception = FilePromiseReception(staging: URL(filePath: "/Staging", directoryHint: .isDirectory))
            receptions.append(reception)
            return reception
        }

        func removeStaging(_ folder: URL) async {}
    }

    @Test func aPromiseDropOnATabReceivesIntoTheTabsFolder() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Inbox", "Other"])
        let window = try await fixture.openWindow(at: "Other", tabs: ["Inbox"])
        let strip = fixture.makeStrip(window)
        let staging = RecordingStaging()
        fixture.app.dragPasteboard.staging = staging
        let source = PromiseSource()
        let pasteboard = fixture.testPasteboard.pasteboard
        pasteboard.clearContents()
        pasteboard.writeObjects([NSFilePromiseProvider(fileType: "com.adobe.pdf", delegate: source)])
        // The private pasteboard stands for the drag pasteboard AppKit hands the drop.
        strip.drops.pasteboardAccess = { pasteboard in
            let spy = SpyPasteboard(pasteboard)
            spy.actsAsDragPasteboard = true
            return spy
        }
        let inbox = try #require(window.tabs.first { $0.location == fixture.location("Inbox") })
        let view = try #require(strip.view(for: inbox.id))
        let info = FakeDraggingInfo(pasteboard: pasteboard)
        info.draggingSourceOperationMask = .copy
        let operation = strip.tabViewDraggingEntered(view, info: info)
        try #require(operation != [], "the tab accepts the promise drag")
        #expect(strip.tabViewPerformDrop(view, info: info))
        #expect(staging.destinations.count == 1)
        #expect(staging.destinations.first??.chromePath == fixture.home + "/Inbox", "received on the target folder's volume")
        // The other app fails to deliver: the drop ends (no job), nothing hangs.
        try #require(staging.receptions.first).complete(.failure(ExplorerError(.readFailed)))
        _ = await strip.drops.pendingDrop?.value
    }

    @Test func theDestinationOfADropTargetIsItsFolder() {
        let folder = URL(filePath: "/Users/alex/Inbox", directoryHint: .isDirectory)
        #expect(ChromeDropSupport.destinationFolder(of: .folder(folder, volumeID: nil, isReadOnly: false, accessClass: nil)) == folder)
        #expect(ChromeDropSupport.destinationFolder(of: .trash) == nil)
        #expect(ChromeDropSupport.destinationFolder(of: .refusing) == nil)
    }
}
