import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerOperations

/// The iCloud Drive warnings for moves out of and deletes in iCloud Drive (MAC-G041 … MAC-G044).
struct CloudRemovalCheckTests {
    // MARK: CloudRemovalCheck (MAC-G041 … MAC-G044)

    static func check(_ harness: EngineHarness, _ urls: [URL], _ operation: CloudRemovalCheck.Operation, settings: AppSettings = AppSettings()) -> CloudRemovalWarning? {
        CloudRemovalCheck.warning(for: urls, operation: operation, settings: settings, provider: harness.ubiquity)
    }

    @Test func sharedItemDeletesDependOnTheRole() throws {
        let harness = try EngineHarness()
        let owned = harness.url("Cloud/Owned")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isShared: true, shareRole: .owner, isFolder: true), for: owned)
        let joined = harness.url("Cloud/joined.txt")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isShared: true, shareRole: .participant), for: joined)
        let owner = try #require(Self.check(harness, [owned], .moveToTrash, settings: settings { $0.files.iCloudWarnBeforeRemoving = false }))
        let ownerText = texts { (owner.title, owner.message) }
        #expect(ownerText.en.0 == "Delete Shared Folder?" && ownerText.de.0 == "Geteilten Ordner löschen?")
        #expect(ownerText.en.1 == "People you shared it with will lose access, and it will be deleted from their devices.")
        #expect(!owner.isSuppressible && owner.isDestructive)
        let participant = try #require(Self.check(harness, [joined], .deletePermanently))
        let participantText = texts { (participant.title, participant.message) }
        #expect(participantText.en.0 == "Delete Shared Item?")
        #expect(participantText.en.1 == "It will be removed from your devices. You can join again with the invitation link.")
        #expect(participantText.de.1 == "Es wird von deinen Geräten entfernt. Über den Einladungslink kannst du wieder teilnehmen.")
    }

    @Test func foldersContainingSharedItemsAreCovered() throws {
        let harness = try EngineHarness()
        let folder = harness.url("Cloud/Folder")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isFolder: true), for: folder)
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isShared: true, shareRole: .owner), for: harness.url("Cloud/Folder/shared.txt"))
        let delete = try #require(Self.check(harness, [folder], .moveToTrash))
        #expect(delete.containsSharedItems)
        #expect(texts { delete.message }.en.hasSuffix("It contains shared items. They are affected too."))
        let move = try #require(Self.check(harness, [folder], .move(destination: harness.url("Local"))))
        #expect(move.kind == .sharedMoveOut)
        #expect(texts { move.message }.en == "Sharing stops, and other people lose access. It contains shared items. They are affected too.")
    }

    @Test func movingASharedItemIntoAnotherSharedFolderNamesIt() throws {
        let harness = try EngineHarness()
        let item = harness.url("Cloud/A/item.txt")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isShared: true, shareRole: .owner), for: item)
        let otherRoot = harness.url("Cloud/Team")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isShared: true, isFolder: true), for: otherRoot)
        harness.ubiquity.setShareRoot(otherRoot, for: otherRoot)
        let warning = try #require(Self.check(harness, [item], .move(destination: harness.url("Cloud/Team/Sub"))))
        #expect(warning.kind == .sharedMoveInto(shareRootName: "Team"))
        let text = texts { warning.message }
        #expect(text.en == "Only the participants of “Team” will have access.")
        #expect(text.de == "Nur die Teilnehmer von „Team“ haben dann Zugriff.")
        #expect(warning.confirmChoice == .moveAnyway)
    }

    @Test func listsAtMostFiveNames() throws {
        let harness = try EngineHarness()
        let items = (1...8).map { harness.url("Cloud/s\($0).txt") }
        for item in items { harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isShared: true, shareRole: .owner), for: item) }
        let warning = try #require(Self.check(harness, items, .moveToTrash))
        let text = texts { warning.informativeText }
        #expect(text.en == "s1.txt\ns2.txt\ns3.txt\ns4.txt\ns5.txt\nand 3 more")
        #expect(text.de?.hasSuffix("und 3 weitere") == true)
    }

    @Test func desktopAndDocumentsFoldersOfOtherMacsAddANote() throws {
        let harness = try EngineHarness()
        let root = try harness.folder("Home/Library/Mobile Documents/com~apple~CloudDocs")
        harness.ubiquity.set(UbiquityInfo(isInICloudDrive: true, isFolder: true), for: root)
        let desktop = try harness.folder("Home/Library/Mobile Documents/com~apple~CloudDocs/Desktop - Studio Mac")
        let warning = try #require(Self.check(harness, [desktop], .moveToTrash))
        #expect(warning.includesDesktopAndDocumentsFolder)
        let text = texts { warning.message }
        #expect(text.en.hasSuffix("Another Mac that stores its Desktop and Documents in iCloud Drive may need this folder."))
        #expect(text.de.hasSuffix("Ein anderer Mac, der seinen Schreibtisch und seine Dokumente in iCloud Drive speichert, benötigt diesen Ordner möglicherweise."))
        let ordinary = try harness.folder("Home/Library/Mobile Documents/com~apple~CloudDocs/Holiday")
        #expect(Self.check(harness, [ordinary], .moveToTrash)?.includesDesktopAndDocumentsFolder == false)
    }

    @Test func syncedDocumentsCountAsICloudDrive() throws {
        let directory = try TemporaryDirectory()
        let info = SystemUbiquityInfo(homeDirectory: directory.url)
        try directory.createFile("Documents/a.txt")
        // Without iCloud Desktop & Documents the folder is local.
        #expect(!info.info(for: directory.url("Documents/a.txt")).isInICloudDrive)
        #expect(!info.isInSyncedDesktopOrDocuments(directory.url("Documents/a.txt")))
        try directory.createFile("Library/Mobile Documents/com~apple~CloudDocs/b.txt")
        let cloud = info.info(for: directory.url("Library/Mobile Documents/com~apple~CloudDocs/b.txt"))
        #expect(cloud.isInICloudDrive && cloud.isUbiquitous)
        #expect(cloud.providerName != nil)
        let local = info.info(for: directory.url("Documents/a.txt"))
        #expect(local == UbiquityInfo(isFolder: false))
        #expect(info.shareRoot(containing: directory.url("Library/Mobile Documents/com~apple~CloudDocs/b.txt")) == nil)
        #expect(!info.containsSharedItem(directory.url("Library/Mobile Documents")))
    }

    @Test func noWarningOutsideTheCloud() throws {
        let harness = try EngineHarness()
        #expect(Self.check(harness, [harness.url("Local/a.txt")], .moveToTrash) == nil)
        #expect(Self.check(harness, [harness.url("Local/a.txt")], .deletePermanently) == nil)
        #expect(Self.check(harness, [harness.url("Local/a.txt")], .move(destination: harness.url("Other"))) == nil)
    }
}
