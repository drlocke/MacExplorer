import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// OPS-G023, DEV-061: which provider holds an item.
struct CloudProviderDetectorTests {
    static let home = URL(fileURLWithPath: "/Users/alex", isDirectory: true)
    static let detector = CloudProviderDetector(homeDirectory: home)

    @Test func providersByPath() throws {
        let iCloud = try #require(Self.detector.provider(for: Self.home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/Report.docx")))
        #expect(iCloud.kind == .iCloudDrive)
        #expect(LocalizationOverride.withLanguage("en") { Self.detector.iCloudDrive.providerName } == "iCloud Drive")
        #expect(iCloud.rootURL.path == "/Users/alex/Library/Mobile Documents/com~apple~CloudDocs")
        #expect(iCloud.appBundleIdentifier == nil)
        let oneDrive = try #require(Self.detector.provider(for: Self.home.appendingPathComponent("Library/CloudStorage/OneDrive-Personal/Docs/a.xlsx")))
        #expect(oneDrive.kind == .oneDrive)
        #expect(oneDrive.providerName == "OneDrive")
        #expect(oneDrive.accountName == "Personal")
        #expect(oneDrive.displayName == "OneDrive \u{2013} Personal")
        #expect(oneDrive.rootURL.path == "/Users/alex/Library/CloudStorage/OneDrive-Personal")
        #expect(oneDrive.appBundleIdentifier == "com.microsoft.OneDrive")
        let google = try #require(Self.detector.provider(for: Self.home.appendingPathComponent("Library/CloudStorage/GoogleDrive-alex@example.com/My Drive")))
        #expect(google.kind == .googleDrive)
        #expect(google.providerName == "Google Drive")
        #expect(google.accountName == "alex@example.com")
        #expect(google.appBundleIdentifier == "com.google.drivefs")
        let dropbox = try #require(Self.detector.provider(for: Self.home.appendingPathComponent("Library/CloudStorage/Dropbox/x")))
        #expect(dropbox.kind == .dropbox)
        #expect(dropbox.accountName == nil)
        #expect(dropbox.displayName == "Dropbox")
        #expect(dropbox.appBundleIdentifier == "com.getdropbox.dropbox")
        let box = try #require(Self.detector.provider(for: Self.home.appendingPathComponent("Library/CloudStorage/Box-Box/x")))
        #expect(box.kind == .box)
        #expect(box.appBundleIdentifier == "com.box.desktop")
        for (folder, name, kind, app) in [
            ("Nextcloud-alex@cloud.example.com", "Nextcloud", CloudProviderKind.nextcloud, "com.nextcloud.desktopclient"),
            ("ProtonDrive-alex@example.com", "Proton Drive", .protonDrive, "ch.protonmail.drive"),
            ("SynologyDrive", "Synology Drive", .synologyDrive, "com.synology.CloudStationUI"),
            ("Egnyte-example", "Egnyte", .egnyte, "com.egnyte.DesktopApp"),
        ] {
            let provider = try #require(Self.detector.provider(for: Self.home.appendingPathComponent("Library/CloudStorage/\(folder)/x")))
            #expect(provider.kind == kind && provider.providerName == name && provider.appBundleIdentifier == app)
            #expect(provider.id == folder)
        }
        let other = try #require(Self.detector.provider(for: Self.home.appendingPathComponent("Library/CloudStorage/pCloudDrive-alex/x")))
        #expect(other.kind == .other)
        #expect(other.providerName == "pCloudDrive")
        #expect(other.appBundleIdentifier == nil)
    }

    @Test func itemsOutsideCloudFoldersHaveNoProvider() {
        #expect(Self.detector.provider(for: Self.home.appendingPathComponent("Documents/a.txt")) == nil)
        #expect(Self.detector.provider(for: Self.home.appendingPathComponent("Library/CloudStorage")) == nil)
        #expect(Self.detector.provider(for: Self.home.appendingPathComponent("Library/CloudStorageX/a")) == nil)
        #expect(!Self.detector.isCloudItem(URL(fileURLWithPath: "/Volumes/USB/a")))
        #expect(Self.detector.isCloudItem(Self.home.appendingPathComponent("Library/CloudStorage/OneDrive-Personal")))
    }

    @Test func rootsOfItems() {
        let appContainer = Self.home.appendingPathComponent("Library/Mobile Documents/iCloud~com~example~app/Documents/a.txt")
        #expect(Self.detector.root(for: appContainer)?.path == "/Users/alex/Library/Mobile Documents/iCloud~com~example~app")
        #expect(Self.detector.provider(for: appContainer)?.kind == .iCloudDrive)
        #expect(Self.detector.root(for: Self.home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/a/b"))?.lastPathComponent
            == "com~apple~CloudDocs")
        #expect(Self.detector.root(for: Self.home.appendingPathComponent("Library/CloudStorage/Dropbox/a/b"))?.lastPathComponent == "Dropbox")
        #expect(Self.detector.root(for: Self.home.appendingPathComponent("Desktop")) == nil)
    }

    @Test func providersAreListedFromTheHomeFolder() throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("Library/Mobile Documents/com~apple~CloudDocs")
        try directory.createFolder("Library/CloudStorage/OneDrive-Personal")
        try directory.createFolder("Library/CloudStorage/Dropbox")
        try directory.createFile("Library/CloudStorage/.hidden", contents: "")
        try directory.createFile("Library/CloudStorage/file.txt", contents: "")
        let providers = CloudProviderDetector(homeDirectory: directory.url).providers()
        #expect(providers.map(\.id) == ["iCloudDrive", "Dropbox", "OneDrive-Personal"], "iCloud Drive first, then by name")
        let empty = try TemporaryDirectory()
        #expect(CloudProviderDetector(homeDirectory: empty.url).providers().isEmpty)
    }

    @Test func providerMessagesNameTheProvider() {
        let oneDrive = CloudProviderDetector.provider(folderName: "OneDrive-Personal", root: URL(fileURLWithPath: "/x"))
        #expect(LocalizationOverride.withLanguage("en") { oneDrive.downloadPhaseText(itemCount: 1) } == "Downloading 1 item from OneDrive…")
        #expect(LocalizationOverride.withLanguage("de") { oneDrive.downloadPhaseText(itemCount: 3) } == "3 Objekte werden aus OneDrive geladen\u{00A0}…")
        let iCloud = LocalizationOverride.withLanguage("en") { Self.detector.iCloudDrive }
        #expect(LocalizationOverride.withLanguage("en") { iCloud.downloadPhaseText(itemCount: 1) } == "Downloading 1 item from iCloud Drive…")
        #expect(LocalizationOverride.withLanguage("en") { oneDrive.downloadingText } == "Downloading from OneDrive…")
        #expect(LocalizationOverride.withLanguage("de") { oneDrive.downloadingText } == "Wird von OneDrive geladen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { oneDrive.openAppTitle } == "Open OneDrive")
        #expect(LocalizationOverride.withLanguage("de") { oneDrive.openAppTitle } == "OneDrive öffnen")
        #expect(oneDrive.cloudRoot.name == "OneDrive \u{2013} Personal")
        #expect(oneDrive.cloudRoot.path == "/x")
    }
}

/// DEV-062, DEV-063, DEV-068 … DEV-070, DEV-073: the availability state of fake resource values.
struct CloudStatusEvaluatorTests {
    struct StateCase: Sendable, CustomStringConvertible {
        var label: String
        var snapshot: CloudResourceSnapshot
        var availability: CloudAvailability
        var description: String { label }
    }

    static let cases: [StateCase] = [
        StateCase(label: "downloaded", snapshot: CloudResourceSnapshot(name: "a", downloadingStatus: .downloaded), availability: .available),
        StateCase(label: "current", snapshot: CloudResourceSnapshot(name: "a", downloadingStatus: .current), availability: .available),
        StateCase(label: "pinned", snapshot: CloudResourceSnapshot(name: "a", downloadingStatus: .current, isPinned: true), availability: .pinned),
        StateCase(label: "cloud only", snapshot: CloudResourceSnapshot(name: "a", downloadingStatus: .notDownloaded), availability: .cloudOnly),
        StateCase(label: "pinned but not yet downloaded", snapshot: CloudResourceSnapshot(name: "a", downloadingStatus: .notDownloaded, isPinned: true),
                  availability: .cloudOnly),
        StateCase(label: "downloading", snapshot: CloudResourceSnapshot(name: "a", downloadingStatus: .notDownloaded, isDownloading: true),
                  availability: .syncing),
        StateCase(label: "download requested", snapshot: CloudResourceSnapshot(name: "a", downloadingStatus: .notDownloaded, downloadRequested: true),
                  availability: .syncing),
        StateCase(label: "uploading", snapshot: CloudResourceSnapshot(name: "a", isUploaded: false, isUploading: true), availability: .syncing),
        StateCase(label: "waiting to upload", snapshot: CloudResourceSnapshot(name: "a", isUploaded: false), availability: .syncing),
        StateCase(label: "waiting to upload while paused", snapshot: CloudResourceSnapshot(name: "a", isUploaded: false, isSyncPaused: true),
                  availability: .paused),
        StateCase(label: "a cloud-only placeholder is uploaded", snapshot: CloudResourceSnapshot(name: "a", downloadingStatus: .notDownloaded,
                                                                                                 isUploaded: false), availability: .cloudOnly),
        StateCase(label: "paused", snapshot: CloudResourceSnapshot(name: "a", isUploading: true, isSyncPaused: true), availability: .paused),
        StateCase(label: "upload error", snapshot: CloudResourceSnapshot(name: "a", uploadingError: "Quota exceeded"), availability: .error),
        StateCase(label: "download error", snapshot: CloudResourceSnapshot(name: "a", downloadingError: "Offline"), availability: .error),
        StateCase(label: "conflict", snapshot: CloudResourceSnapshot(name: "a", uploadingError: "x", hasUnresolvedConflicts: true), availability: .conflict),
        StateCase(label: "excluded", snapshot: CloudResourceSnapshot(name: "a", hasUnresolvedConflicts: true, isExcludedFromSync: true),
                  availability: .excluded),
        StateCase(label: ".nosync", snapshot: CloudResourceSnapshot(name: "node_modules.nosync"), availability: .excluded),
        StateCase(label: ".NOSYNC", snapshot: CloudResourceSnapshot(name: "Cache.NOSYNC"), availability: .excluded),
    ]

    @Test(arguments: cases)
    func resourceValuesMapToStates(_ item: StateCase) {
        #expect(CloudStatusEvaluator.state(item.snapshot).availability == item.availability)
    }

    @Test func statesInTheDeclaredOrderWithTheirSymbols() {
        #expect(CloudAvailability.allCases.sorted() == CloudAvailability.allCases)
        #expect(CloudAvailability.allCases.map(\.rawValue) == ["pinned", "available", "cloudOnly", "syncing", "paused", "error", "conflict", "excluded"])
        #expect(CloudAvailability.allCases.map(\.symbolName) == [
            "checkmark.circle.fill", "checkmark.circle", "icloud", "arrow.triangle.2.circlepath", "pause.circle", "xmark.circle.fill",
            "exclamationmark.triangle.fill", "icloud.slash",
        ])
        let values = PropertyEnumeration.enumeration(.cloudStatus).values.map(\.id)
        #expect(values == CloudAvailability.allCases.map(\.rawValue), "the same order as Core's enumeration")
    }

    @Test func textsMatchTheAvailabilityStatusWording() {
        let english = LocalizationOverride.withLanguage("en") { CloudAvailability.allCases.map(\.localizedText) }
        #expect(english.prefix(3) == ["Always available on this device", "Available on this device", "Available when online"])
        let german = LocalizationOverride.withLanguage("de") { CloudAvailability.allCases.map(\.localizedText) }
        #expect(german.prefix(3) == ["Immer auf diesem Gerät verfügbar", "Auf diesem Gerät verfügbar", "Verfügbar, wenn online"])
        for availability in CloudAvailability.allCases {
            let state = CloudItemState(availability: availability)
            #expect(LocalizationOverride.withLanguage("en") { state.accessibilityText } == english[CloudAvailability.allCases.firstIndex(of: availability)!],
                    "the icon's accessibility text is the Availability status text")
        }
    }

    @Test func syncingWithAPercentage() {
        let state = CloudStatusEvaluator.state(CloudResourceSnapshot(name: "a", downloadingStatus: .notDownloaded, isDownloading: true,
                                                                     transferProgress: 0.449))
        #expect(state.percent == 45)
        #expect(state.isDownloading)
        #expect(LocalizationOverride.withLanguage("en") { state.localizedText } == "Sync pending (45\u{00A0}%)")
        #expect(LocalizationOverride.withLanguage("de") { state.localizedText } == "Synchronisierung ausstehend (45\u{00A0}%)")
        #expect(state.coreStatus == .downloading(progress: 0.449))
        let uploading = CloudStatusEvaluator.state(CloudResourceSnapshot(name: "a", isUploaded: false, isUploading: true, transferProgress: 2))
        #expect(uploading.percent == 100)
        #expect(uploading.coreStatus == .uploading(progress: 2))
        let noProgress = CloudStatusEvaluator.state(CloudResourceSnapshot(name: "a", downloadingStatus: .current, transferProgress: 0.5))
        #expect(noProgress.progress == nil, "progress only while syncing")
    }

    @Test func anItemThatIsNotUploadedYetShowsFindersWaitingToUpload() {
        let waiting = CloudStatusEvaluator.state(CloudResourceSnapshot(name: "Report.docx", downloadingStatus: .current, isUploaded: false))
        #expect(waiting.availability == .syncing)
        #expect(waiting.isWaitingToUpload)
        #expect(waiting.isUploading, "the transfer direction is up")
        #expect(!waiting.isDownloading)
        #expect(waiting.symbolName == "arrow.triangle.2.circlepath")
        #expect(waiting.coreStatus == .waitingToUpload)
        #expect(LocalizationOverride.withLanguage("en") { waiting.tooltip } == "Waiting to Upload")
        #expect(LocalizationOverride.withLanguage("de") { waiting.tooltip } == "Auf Upload warten")
        #expect(LocalizationOverride.withLanguage("en") { CloudItemState.waitingToUploadText } == "Waiting to Upload")
        #expect(LocalizationOverride.withLanguage("de") { CloudItemState.waitingToUploadText } == "Auf Upload warten")
        // The Status column and the icon's accessibility text keep the Availability wording.
        #expect(LocalizationOverride.withLanguage("en") { waiting.localizedText } == "Sync pending")
        #expect(LocalizationOverride.withLanguage("de") { waiting.localizedText } == "Synchronisierung ausstehend")
        #expect(LocalizationOverride.withLanguage("en") { waiting.accessibilityText } == "Sync pending")
        #expect(waiting.propertyValue == .string("syncing"))

        let uploading = CloudStatusEvaluator.state(CloudResourceSnapshot(name: "a", isUploaded: false, isUploading: true, transferProgress: 0.2))
        #expect(!uploading.isWaitingToUpload, "a running upload is not waiting")
        #expect(uploading.coreStatus == .uploading(progress: 0.2))
        #expect(LocalizationOverride.withLanguage("en") { uploading.tooltip } == "Sync pending (20\u{00A0}%)")
        let uploaded = CloudStatusEvaluator.state(CloudResourceSnapshot(name: "a", isUploaded: true))
        #expect(!uploaded.isWaitingToUpload && !uploaded.isUploading)
        #expect(uploaded.availability == .available)
        for snapshot in [
            CloudResourceSnapshot(name: "a", isUploaded: false, uploadingError: "Your OneDrive is full."),
            CloudResourceSnapshot(name: "a", isUploaded: false, isSyncPaused: true),
            CloudResourceSnapshot(name: "a", isUploaded: false, hasUnresolvedConflicts: true),
            CloudResourceSnapshot(name: "a.nosync", isUploaded: false),
            CloudResourceSnapshot(name: "a", isUbiquitous: false, isUploaded: false),
        ] {
            let state = CloudStatusEvaluator.state(snapshot)
            #expect(!state.isWaitingToUpload, "\(state.availability): an error, a pause, a conflict or an exclusion wins")
            #expect(LocalizationOverride.withLanguage("en") { state.tooltip } != "Waiting to Upload")
        }
        #expect(CloudItemState(availability: .syncing, isWaitingToUpload: true).isUploading, "waiting implies the upload direction")
        #expect(LocalizationOverride.withLanguage("en") { CloudItemState(availability: .available, isWaitingToUpload: true).tooltip }
            == "Available on this device", "the Finder term belongs to the syncing badge only")
    }

    @Test func errorsCarryTheProviderText() {
        let state = CloudStatusEvaluator.state(CloudResourceSnapshot(name: "a", uploadingError: "Your OneDrive is full."))
        #expect(state.errorMessage == "Your OneDrive is full.")
        #expect(state.isSyncIssue)
        #expect(state.symbolName == "xmark.circle.fill")
        #expect(LocalizationOverride.withLanguage("en") { state.tooltip }.hasSuffix(": Your OneDrive is full."))
        #expect(state.coreStatus == .error(message: "Your OneDrive is full."))
        let conflict = CloudItemState(availability: .conflict)
        #expect(conflict.isSyncIssue)
        #expect(!CloudItemState(availability: .available).isSyncIssue)
        #expect(CloudStatusService.syncIssueCount([state, conflict, CloudItemState(availability: .cloudOnly)]) == 2)
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusEvaluator.syncIssuesText(count: 1) } == "1 sync issue")
        #expect(LocalizationOverride.withLanguage("en") { CloudStatusEvaluator.syncIssuesText(count: 3) } == "3 sync issues")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusEvaluator.syncIssuesText(count: 1) } == "1 Synchronisierungsproblem")
        #expect(LocalizationOverride.withLanguage("de") { CloudStatusEvaluator.syncIssuesText(count: 2) } == "2 Synchronisierungsprobleme")
    }

    @Test func pinnedTooltipNamesFindersTerm() {
        let pinned = CloudItemState(availability: .pinned, isPinned: true)
        #expect(LocalizationOverride.withLanguage("en") { pinned.tooltip } == "Always available on this device (Finder: “Keep Downloaded”)")
        #expect(pinned.coreStatus == .pinned)
        #expect(CloudItemState(availability: .available).coreStatus == .downloaded)
        #expect(CloudItemState(availability: .cloudOnly).coreStatus == .cloudOnly)
        #expect(CloudItemState(availability: .paused).coreStatus == .paused)
        #expect(CloudItemState(availability: .excluded).coreStatus == .excluded)
        #expect(CloudItemState(availability: .available).propertyValue == .string("available"))
    }

    // MARK: Sharing (DEV-070)

    static let anna = PersonNameComponents(givenName: "Anna", familyName: "Müller")

    @Test func sharedItemsShowThePeopleOverlayAndTheOwner() {
        let sharing = CloudSharingInfo(role: .participant, permissions: .readWrite, owner: Self.anna, mostRecentEditor: Self.anna)
        let state = CloudStatusEvaluator.state(CloudResourceSnapshot(name: "a", sharing: sharing))
        #expect(state.isShared)
        #expect(state.overlaySymbolName == "person.2.fill")
        #expect(sharing.sharingStatusID == "sharedWithYou")
        #expect(LocalizationOverride.withLanguage("en") { sharing.sharedByText } == "Anna Müller")
        #expect(LocalizationOverride.withLanguage("en") { sharing.detailsLine } == "Shared by Anna Müller · You can make changes")
        #expect(LocalizationOverride.withLanguage("de") { sharing.detailsLine } == "Geteilt von Anna Müller · Du kannst Änderungen vornehmen")
        #expect(LocalizationOverride.withLanguage("en") { sharing.sharingStatusText } == "Shared with you")
        #expect(LocalizationOverride.withLanguage("de") { sharing.sharingStatusText } == "Mit dir geteilt")
        let readOnly = CloudSharingInfo(role: .participant, permissions: .readOnly, owner: Self.anna)
        #expect(LocalizationOverride.withLanguage("en") { readOnly.detailsLine } == "Shared by Anna Müller · View only")
        #expect(LocalizationOverride.withLanguage("de") { readOnly.detailsLine } == "Geteilt von Anna Müller · Nur anzeigen")
        let unknown = CloudSharingInfo(role: .participant, permissions: .readOnly)
        #expect(LocalizationOverride.withLanguage("en") { unknown.detailsLine } == "Shared by someone · View only")
        #expect(unknown.sharedByText == nil)
        #expect(!CloudItemState(availability: .available).isShared)
        #expect(CloudItemState(availability: .available).overlaySymbolName == nil)
    }

    @Test func ownItemsAreSharedByYou() {
        let own = CloudSharingInfo(role: .owner, permissions: .readWrite)
        #expect(own.sharingStatusID == "shared")
        #expect(LocalizationOverride.withLanguage("en") { own.sharingStatusText } == "Shared")
        #expect(LocalizationOverride.withLanguage("de") { own.sharingStatusText } == "Geteilt")
        #expect(LocalizationOverride.withLanguage("en") { own.sharedByText } == "You")
        #expect(LocalizationOverride.withLanguage("de") { own.sharedByText } == "Du")
        #expect(LocalizationOverride.withLanguage("en") { own.detailsLine } == "Shared by you")
        #expect(LocalizationOverride.withLanguage("de") { own.detailsLine } == "Von dir geteilt")
    }

    @Test func sharedStateAccessibilityAndProperties() {
        let sharing = CloudSharingInfo(role: .participant, permissions: .readWrite, owner: Self.anna, mostRecentEditor: Self.anna)
        let state = CloudItemState(availability: .available, isShared: true, sharing: sharing)
        #expect(LocalizationOverride.withLanguage("en") { state.accessibilityText } == "Available on this device, Shared with you")
        let values = LocalizationOverride.withLanguage("en") { state.propertyValues }
        #expect(values[.cloudStatus] == .string("available"))
        #expect(values[.availabilityStatus] == .string("available"))
        #expect(values[.sharingStatus] == .string("sharedWithYou"))
        #expect(values[.sharedBy] == .string("Anna Müller"))
        #expect(values[.lastEditedBy] == .string("Anna Müller"))
        #expect(CloudItemState(availability: .available).propertyValues[.sharingStatus] == nil)
    }
}
