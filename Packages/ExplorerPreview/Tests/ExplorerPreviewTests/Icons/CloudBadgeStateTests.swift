import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerPreview

/// DEV-062, OPS-G024: the cloud badge of every Core cloud status; an item waiting for its upload
/// keeps the syncing symbol and reads Finder's "Waiting to Upload" / „Auf Upload warten“.
@Suite struct CloudBadgeStateTests {
    @Test func everyCoreStatusMapsToItsBadge() {
        #expect(CloudBadgeState(.pinned) == .pinned)
        #expect(CloudBadgeState(.downloaded) == .available)
        #expect(CloudBadgeState(.cloudOnly) == .cloudOnly)
        #expect(CloudBadgeState(.downloading(progress: 0.45)) == .syncing)
        #expect(CloudBadgeState(.downloading(progress: nil)) == .syncing)
        #expect(CloudBadgeState(.uploading(progress: 0.45)) == .syncing)
        #expect(CloudBadgeState(.uploading(progress: nil)) == .syncing)
        #expect(CloudBadgeState(.waitingToUpload) == .waitingToUpload)
        #expect(CloudBadgeState(.paused) == .paused)
        #expect(CloudBadgeState(.error(message: "Quota exceeded")) == .error)
        #expect(CloudBadgeState(.excluded) == .excluded)
    }

    @Test func waitingToUploadKeepsTheSyncingSymbol() {
        #expect(CloudBadgeState.waitingToUpload.symbolName == "arrow.triangle.2.circlepath")
        #expect(CloudBadgeState.waitingToUpload.symbolName == CloudBadgeState.syncing.symbolName)
        #expect(NSImage(systemSymbolName: CloudBadgeState.waitingToUpload.symbolName, accessibilityDescription: nil) != nil)
        #expect(IconBadge.cloud(.waitingToUpload).position == IconBadge.cloud(.syncing).position)
    }

    @Test func waitingToUploadDrawsTheSyncingBadge() throws {
        let service = IconService(source: CountingIconSource())
        let waiting = try #require(service.badge(.cloud(.waitingToUpload), pointSize: 16, scale: 2))
        let syncing = try #require(service.badge(.cloud(.syncing), pointSize: 16, scale: 2))
        #expect(waiting.cgImage.width == 32)
        #expect(waiting.badges == [.cloud(.waitingToUpload)])
        let waitingPixels = try #require(waiting.cgImage.dataProvider?.data as Data?)
        let syncingPixels = try #require(syncing.cgImage.dataProvider?.data as Data?)
        #expect(waitingPixels == syncingPixels)
        #expect(waitingPixels.contains { $0 != 0 })
    }

    @Test(arguments: [("en", "Waiting to Upload"), ("de", "Auf Upload warten")])
    func waitingToUploadReadsFindersTerm(language: String, text: String) {
        // The label is the badge's tooltip and its VoiceOver text (A11Y-G002).
        #expect(LocalizationOverride.withLanguage(language) { CloudBadgeState.waitingToUpload.label } == text)
        #expect(LocalizationOverride.withLanguage(language) { IconBadge.cloud(.waitingToUpload).accessibilityDescription } == text)
        let service = IconService(source: CountingIconSource())
        let thumbnail = ThumbnailImage(cgImage: TestImages.solid(width: 64, height: 64), scale: 2, source: .imageIO)
        let composite = service.composite(thumbnail, pointSize: 32, badges: [.cloud(.waitingToUpload)])
        #expect(LocalizationOverride.withLanguage(language) { composite?.badgeDescription } == text)
    }

    @Test(arguments: [("en", "Sync pending"), ("de", "Synchronisierung ausstehend")])
    func aRunningTransferStillReadsTheAvailabilityStatus(language: String, text: String) {
        #expect(LocalizationOverride.withLanguage(language) { CloudBadgeState(.uploading(progress: 0.45)).label } == text)
        #expect(LocalizationOverride.withLanguage(language) { CloudBadgeState.syncing.label } == text)
    }

    @Test func theOtherStatesReadTheirAvailabilityStatusFromCore() {
        let enumeration = PropertyEnumeration.enumeration(.cloudStatus)
        for language in ["en", "de"] {
            for state in CloudBadgeState.allCases where state != .waitingToUpload {
                let expected = LocalizationOverride.withLanguage(language) { enumeration.label(for: state.rawValue) }
                #expect(LocalizationOverride.withLanguage(language) { state.label } == expected, "\(state) in \(language)")
            }
            let waiting = LocalizationOverride.withLanguage(language) { CloudBadgeState.waitingToUpload.label }
            #expect(waiting != LocalizationOverride.withLanguage(language) { CloudBadgeState.syncing.label })
        }
    }

    @Test func coresEnumerationOrderIsUnaffected() {
        // Sorting, grouping and filtering use Core's declared `cloudStatus` order (DEV-062); the
        // waiting badge is a variant of syncing there, placed right after it in the badge order.
        let enumeration = PropertyEnumeration.enumeration(.cloudStatus)
        #expect(enumeration.values.map(\.id) == CloudBadgeState.allCases.filter { $0 != .waitingToUpload }.map(\.rawValue))
        #expect(CloudBadgeState.allCases.firstIndex(of: .waitingToUpload) == CloudBadgeState.allCases.firstIndex(of: .syncing).map { $0 + 1 })
        #expect(CloudBadgeState.waitingToUpload.enumerationValueID == "syncing")
        for state in CloudBadgeState.allCases where state != .waitingToUpload {
            #expect(state.enumerationValueID == state.rawValue)
        }
        let statuses: [CloudItemStatus] = [
            .pinned, .downloaded, .cloudOnly, .downloading(progress: 0.45), .uploading(progress: nil), .waitingToUpload, .paused,
            .error(message: "Quota exceeded"), .excluded,
        ]
        for status in statuses {
            #expect(CloudBadgeState(status).enumerationValueID == PropertyEnumeration.cloudStatusID(status), "\(status)")
        }
    }
}
