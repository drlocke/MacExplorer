import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// MAC-G021: dropping files on a tag inside All Tags tags them (no move, no copy); file promises
/// are refused; the empty space of All Tags still refuses drops.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct TagItemDropTests {
    @Test func droppingAFileOnATagOfAllTagsTagsIt() async throws {
        let fixture = try await BrowserFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        fixture.fakes.tagUsage.set([.init(name: "Red", itemCount: 2)])
        let file = fixture.files(["report.txt"], in: "Documents")[0]
        let controller = try await fixture.open(location: .allTags)
        try await eventuallyOnMain("All Tags lists Red") { fixture.tab.contents.snapshot.items.contains { $0.name == "Red" } }
        let red = try #require(fixture.tab.contents.snapshot.items.first { $0.name == "Red" })
        #expect(VirtualItems.navigationLocation(of: red) == .tag(TagRef(name: "Red")))

        let info = FakeDraggingInfo(urls: [file.url], window: fixture.hostWindow)
        defer { info.release() }
        let target = fixture.context.dropTarget
        let proposal = target.proposal(for: info, over: red, modifierFlags: [])
        #expect(proposal.highlight == .item(red.id))
        #expect(!proposal.operation.isEmpty)
        #expect(proposal.description == nil, "tag drops show the generic badge without a caption")
        guard case .tag(let decision) = proposal.action, case .addTag(let tag) = decision.operation else {
            Issue.record("no tag drop: \(proposal.action)")
            return
        }
        #expect(tag.name == "Red")

        // Performing it writes the tag; nothing is moved or copied.
        #expect(target.perform(proposal, info: info, at: .zero, in: controller.view))
        try await eventuallyOnMain("the file is tagged") {
            if case .writeProperties(_, let changes)? = fixture.fakes.jobs.intents.last { return !changes.isEmpty }
            return false
        }
        #expect(!fixture.fakes.jobs.intents.contains { intent in
            switch intent {
            case .move, .copy, .transfer: true
            default: false
            }
        })

        // Empty space of All Tags still refuses.
        #expect(target.proposal(for: info, over: nil, modifierFlags: []).operation.isEmpty)
    }

    @Test func aDragWithoutFilesIsRefusedOnATag() async throws {
        let fixture = try await BrowserFixture.make()
        _ = fixture.app.stores.tags.add("Red", color: .red)
        try await fixture.open(location: .allTags)
        try await eventuallyOnMain("All Tags lists Red") { fixture.tab.contents.snapshot.items.contains { $0.name == "Red" } }
        let red = try #require(fixture.tab.contents.snapshot.items.first { $0.name == "Red" })
        let text = FakeDraggingInfo(urls: [], window: fixture.hostWindow)
        defer { text.release() }
        text.pasteboard.setString("plain text", forType: .string)
        #expect(fixture.context.dropTarget.proposal(for: text, over: red, modifierFlags: []).operation.isEmpty)
    }
}
