import Foundation
import Testing
@testable import ExplorerCore

/// The list of files whose space is freed after the upload (DEV-210).
@Suite struct CloudSpaceQueueTests {
    private let start = Date(timeIntervalSince1970: 1_780_000_000)
    private let cloud = "OneDrive-Personal"

    private func queue(_ paths: [String], origin: CloudSpaceTicket.Origin = .setting) -> CloudSpaceQueue {
        var queue = CloudSpaceQueue()
        queue.add(paths, cloudID: cloud, origin: origin, at: start)
        return queue
    }

    @Test func nothingIsFreedBeforeTheUserAsksForIt() {
        #expect(AppSettings.CloudFreePolicy.standard == .never)
        var settings = AppSettings()
        #expect(settings.files.cloudFreePolicy(for: cloud) == .never)
        settings.files.setCloudFreePolicy(.afterSevenDays, for: cloud)
        #expect(settings.files.cloudFreePolicy(for: cloud) == .afterSevenDays)
        #expect(settings.files.cloudFreePolicy(for: "Dropbox") == .never, "every cloud has its own choice")
        settings.files.setCloudFreePolicy(.never, for: cloud)
        #expect(settings.files.cloudFreeAfterUpload == [cloud: .never], "a choice stays a choice, whatever the default becomes")
    }

    @Test func aTicketIsDueSoonAndThenLessAndLessOften() {
        var queue = queue(["/c/a"])
        #expect(queue.due(at: start).isEmpty)
        #expect(queue.nextLook == start.addingTimeInterval(60))
        var now = start
        for delay in CloudSpaceQueue.delays + [3_600, 3_600] {
            queue.postpone("/c/a", at: now)
            #expect(queue.nextLook == now.addingTimeInterval(delay))
            now = now.addingTimeInterval(delay)
            #expect(queue.due(at: now).map(\.path) == ["/c/a"])
        }
    }

    @Test func aFileThatNeverUploadsIsGivenUp() {
        var queue = queue(["/c/a"])
        queue.postpone("/c/a", at: start)
        queue.postpone("/c/a", at: start.addingTimeInterval(CloudSpaceQueue.patience - 1))
        #expect(queue.tickets.count == 1)
        queue.postpone("/c/a", at: start.addingTimeInterval(CloudSpaceQueue.patience))
        #expect(queue.tickets.isEmpty)
    }

    @Test func waitingForDaysIsNoFailure() {
        var queue = queue(["/c/a"])
        queue.postpone("/c/a", at: start)
        let later = start.addingTimeInterval(604_800)
        queue.wait("/c/a", until: later)
        #expect(queue.nextLook == later)
        #expect(queue.tickets.first?.blockedSince == nil)
    }

    @Test func theListHasALimitAndDropsTheOldest() {
        var queue = queue(["/c/first"])
        queue.add((0..<CloudSpaceQueue.limit).map { "/c/\($0)" }, cloudID: cloud, origin: .setting, at: start)
        #expect(queue.tickets.count == CloudSpaceQueue.limit)
        #expect(!queue.tickets.contains { $0.path == "/c/first" })
    }

    @Test func movedFilesAreFollowed() {
        var queue = queue(["/c/folder/a", "/c/folder", "/c/folders/b"])
        queue.follow(from: "/c/folder", to: "/c/new")
        #expect(queue.tickets.map(\.path) == ["/c/new/a", "/c/new", "/c/folders/b"])
    }

    @Test func anEndedUploadIsLookedAtAtOnce() {
        var queue = queue(["/c/a", "/c/b"])
        queue.postpone("/c/a", at: start)
        queue.postpone("/c/a", at: start)
        queue.uploadsEnded(in: cloud, at: start.addingTimeInterval(5))
        #expect(queue.due(at: start.addingTimeInterval(5)).map(\.path) == ["/c/a"], "only what waited for an upload")
        queue.uploadsEnded(in: "Dropbox", at: start)
        #expect(queue.due(at: start).isEmpty)
    }

    @Test func aCloudThatRefusesIsLeftAloneAndSaidOnce() {
        var queue = queue(["/c/a"])
        let first = queue.recordRefusal(in: cloud, problem: .refused)
        #expect(!first)
        let second = queue.recordRefusal(in: cloud, problem: .refused)
        #expect(!second)
        let third = queue.recordRefusal(in: cloud, problem: .refused)
        #expect(third, "the third refusal in a row is one too many")
        let fourth = queue.recordRefusal(in: cloud, problem: .refused)
        #expect(!fourth, "the user hears it only once")
        #expect(queue.isSuspended(cloud))
        #expect(queue.nextLook == nil, "no timer runs for it")
        #expect(queue.due(at: .distantFuture).isEmpty)
        queue.add(["/d/x"], cloudID: "Dropbox", origin: .setting, at: start)
        #expect(queue.due(at: .distantFuture).map(\.path) == ["/d/x"], "other clouds go on")
        queue.resume(cloud, at: start)
        #expect(queue.due(at: start).map(\.path) == ["/c/a"])
    }

    @Test func aSuccessForgetsEarlierRefusals() {
        var queue = CloudSpaceQueue()
        _ = queue.recordRefusal(in: cloud, problem: .refused)
        _ = queue.recordRefusal(in: cloud, problem: .refused)
        queue.recordSuccess(in: cloud)
        let again = queue.recordRefusal(in: cloud, problem: .refused)
        #expect(!again)
        #expect(!queue.isSuspended(cloud))
    }

    @Test func turningTheSettingOffKeepsWhatRulesAskedFor() {
        var queue = queue(["/c/a"])
        queue.add(["/c/b"], cloudID: cloud, origin: .rule, at: start)
        queue.removeTickets(of: .setting, cloudID: cloud)
        #expect(queue.tickets.map(\.path) == ["/c/b"])
        queue.keep(clouds: ["Dropbox"])
        #expect(queue.tickets.isEmpty)
    }

    @Test func theListSurvivesCoding() throws {
        var queue = queue(["/c/a"], origin: .rule)
        queue.postpone("/c/a", at: start)
        _ = queue.recordRefusal(in: cloud, problem: .unknownStatus)
        #expect(try JSONDecoder().decode(CloudSpaceQueue.self, from: JSONEncoder().encode(queue)) == queue)
    }
}
