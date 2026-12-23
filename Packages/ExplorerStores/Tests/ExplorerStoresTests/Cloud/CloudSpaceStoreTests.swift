import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerStores

/// `CloudSpaceStore` (DEV-210).
@Suite(.timeLimit(.minutes(3)))
struct CloudSpaceStoreTests {
    private let date = Date(timeIntervalSince1970: 1_780_000_000)

    @Test func whatIsStillToBeFreedSurvivesARestart() async throws {
        let fixture = try StoreFixture()
        let store = await CloudSpaceStore.open(fixture.environment)
        #expect(store.queue.tickets.isEmpty)
        store.update { $0.add(["/c/a", "/c/b"], cloudID: "Dropbox", origin: .setting, at: date) }
        let isSuspended = store.update { queue in (0..<3).map { _ in queue.recordRefusal(in: "Dropbox", problem: .refused) }.last }
        #expect(isSuspended == true)
        await store.flush()
        let reopened = await CloudSpaceStore.open(fixture.environment)
        #expect(reopened.queue == store.queue)
        #expect(reopened.queue.isSuspended("Dropbox"), "a cloud that refused is not asked again after a restart")
    }

    @Test func aDamagedFileFreesNothing() async throws {
        let fixture = try StoreFixture()
        try fixture.writeStoreFile(StoreFileName.cloudSpace, #"{"version": 1, "queue": {"tickets": 7}}"#)
        let store = await CloudSpaceStore.open(fixture.environment)
        #expect(store.queue == CloudSpaceQueue())
    }
}
