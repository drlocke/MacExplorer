import Darwin
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerOperations

/// The classification table of OPS-G029 and the refinements of OPS-066 … OPS-072, OPS-G021,
/// OPS-G026, row by row.
struct ErrorClassifierTests {
    typealias Handling = ErrorClassifier.Handling
    typealias VolumeState = ErrorClassifier.VolumeState

    struct Row: CustomTestStringConvertible, Sendable {
        var code: Int32
        var phase: IOPhase
        var volume: VolumeState
        var kind: ExplorerError.Kind
        var handling: Handling
        var testDescription: String { "errno \(code) in \(phase.rawValue) → \(kind.classID)" }
    }

    static let network = VolumeState(isNetwork: true)
    static let gone = VolumeState(isPresent: false)
    static let removable = VolumeState(isRemovableOrOptical: true)

    static let rows: [Row] = [
        Row(code: EIO, phase: .sourceDataRead, volume: .local, kind: .readFailed, handling: .retryWithSmallerBlocks),
        Row(code: EIO, phase: .sourceMetadataRead, volume: .local, kind: .corrupt, handling: .ask),
        Row(code: EIO, phase: .destinationWrite, volume: .local, kind: .writeFailed, handling: .retryOnceThenAsk),
        Row(code: EIO, phase: .destinationFlush, volume: .local, kind: .writeFailed, handling: .retryOnceThenAsk),
        Row(code: EIO, phase: .sourceDataRead, volume: gone, kind: .deviceGone, handling: .waitForDevice),
        Row(code: EDEVERR, phase: .sourceDataRead, volume: .local, kind: .deviceError, handling: .ask),
        Row(code: ENXIO, phase: .destinationWrite, volume: .local, kind: .deviceGone, handling: .waitForDevice),
        Row(code: ENODEV, phase: .sourceDataRead, volume: .local, kind: .deviceGone, handling: .waitForDevice),
        Row(code: EBADF, phase: .sourceDataRead, volume: gone, kind: .deviceGone, handling: .waitForDevice),
        Row(code: EBADF, phase: .sourceDataRead, volume: .local, kind: .underlying, handling: .internalFault),
        Row(code: EPWROFF, phase: .destinationWrite, volume: .local, kind: .deviceNotReady, handling: .waitForDevice),
        Row(code: ENOTCONN, phase: .sourceDataRead, volume: network, kind: .networkLost, handling: .waitForNetwork),
        Row(code: ESTALE, phase: .destinationWrite, volume: network, kind: .networkLost, handling: .waitForNetwork),
        Row(code: ECONNRESET, phase: .sourceDataRead, volume: network, kind: .networkLost, handling: .waitForNetwork),
        Row(code: ENETRESET, phase: .sourceDataRead, volume: network, kind: .networkLost, handling: .waitForNetwork),
        Row(code: ETIMEDOUT, phase: .sourceDataRead, volume: network, kind: .networkLost, handling: .waitForNetwork),
        Row(code: ETIMEDOUT, phase: .sourceDataRead, volume: removable, kind: .readFailed, handling: .retryWithSmallerBlocks),
        Row(code: ETIMEDOUT, phase: .destinationWrite, volume: .local, kind: .timeout, handling: .ask),
        Row(code: EINTR, phase: .sourceDataRead, volume: .local, kind: .underlying, handling: .retrySilently),
        Row(code: EMFILE, phase: .sourceMetadataRead, volume: .local, kind: .tooManyOpenFiles, handling: .retryAfterReleasingDescriptors),
        Row(code: ENFILE, phase: .sourceMetadataRead, volume: .local, kind: .systemFileTableFull, handling: .ask),
        Row(code: EACCES, phase: .create, volume: .local, kind: .accessDenied, handling: .ask),
        Row(code: EPERM, phase: .create, volume: .local, kind: .accessDenied, handling: .ask),
        Row(code: ENOSPC, phase: .destinationWrite, volume: .local, kind: .diskFull, handling: .ask),
        Row(code: EDQUOT, phase: .destinationWrite, volume: .local, kind: .diskFull, handling: .ask),
        Row(code: ENAMETOOLONG, phase: .create, volume: .local, kind: .nameTooLong, handling: .ask),
        Row(code: EROFS, phase: .create, volume: .local, kind: .readOnlyVolume, handling: .ask),
        Row(code: ENOENT, phase: .sourceMetadataRead, volume: .local, kind: .notFound, handling: .ask),
        Row(code: EBUSY, phase: .delete, volume: .local, kind: .fileInUse, handling: .ask),
        Row(code: ETXTBSY, phase: .delete, volume: .local, kind: .fileInUse, handling: .ask),
        Row(code: EFBIG, phase: .destinationWrite, volume: .local, kind: .fileTooLarge, handling: .ask),
    ]

    @Test(arguments: rows)
    func tableRow(_ row: Row) {
        let classification = ErrorClassifier.classify(errno: row.code, phase: row.phase, volume: row.volume)
        #expect(classification.kind == row.kind)
        #expect(classification.handling == row.handling)
    }

    @Test func permissionErrorsAreRefinedByFlagsAndLocation() {
        #expect(ErrorClassifier.classify(errno: EPERM, phase: .delete, flags: UInt32(SF_IMMUTABLE)).kind == .protectedBySystem)
        #expect(ErrorClassifier.classify(errno: EPERM, phase: .delete, flags: UInt32(SF_RESTRICTED)).kind == .protectedBySystem)
        #expect(ErrorClassifier.classify(errno: EPERM, phase: .delete, flags: UInt32(UF_IMMUTABLE)).kind == .itemLocked)
        #expect(ErrorClassifier.classify(errno: EPERM, phase: .create, privacyProtected: true).kind == .privacyDenied)
        #expect(ErrorClassifier.classify(errno: EPERM, phase: .create, systemProtectedPath: true).kind == .protectedBySystem)
        #expect(ErrorClassifier.classify(errno: EACCES, phase: .create, systemProtectedPath: true).kind == .protectedBySystem)
        // EACCES is never a privacy denial (OPS-072: EPERM, not EACCES).
        #expect(ErrorClassifier.classify(errno: EACCES, phase: .create, privacyProtected: true).kind == .accessDenied)
    }

    @Test func earlyEndOfFileMeansAChangedSourceOrAVanishedDevice() {
        #expect(ErrorClassifier.classifyEarlyEndOfFile(volume: .local).kind == .sourceChanged)
        #expect(ErrorClassifier.classifyEarlyEndOfFile(volume: Self.gone).handling == .waitForDevice)
    }

    @Test func retryAndAdministratorOffers() {
        #expect(ErrorClassifier.isRetryable(.readFailed))
        #expect(ErrorClassifier.isRetryable(.diskFull))
        #expect(!ErrorClassifier.isRetryable(.protectedBySystem))
        #expect(!ErrorClassifier.isRetryable(.fileTooLarge))
        #expect(!ErrorClassifier.isRetryable(.specialFile))
        #expect(ErrorClassifier.canRetryAsAdministrator(.accessDenied))
        #expect(ErrorClassifier.canRetryAsAdministrator(.itemLocked))
        #expect(!ErrorClassifier.canRetryAsAdministrator(.privacyDenied))
        #expect(!ErrorClassifier.canRetryAsAdministrator(.protectedBySystem))
    }

    @Test func failuresCarryTheirPhaseAndTechnicalDetails() {
        let url = URL(fileURLWithPath: "/tmp/x/a.txt")
        let failure = ErrorClassifier.failure(errno: EMFILE, phase: .sourceMetadataRead, url: url)
        #expect(failure.error.kind == .tooManyOpenFiles)
        #expect(failure.error.posixCode == EMFILE)
        #expect(failure.error.posixName == "EMFILE")
        #expect(failure.context?.phase == .sourceMetadataRead)
        #expect(failure.isRetryable)
        #expect(!failure.canRetryAsAdministrator)
        let details = LocalizationOverride.withLanguage("en") { failure.error.technicalDetails }
        #expect(details.contains("24"))
        #expect(details.contains("EMFILE"))
    }

    @Test func failuresUnderSIPPathsOfferNoAdministrator() {
        let failure = ErrorClassifier.failure(errno: EPERM, phase: .delete, url: URL(fileURLWithPath: "/System/Library/x"))
        #expect(failure.error.kind == .protectedBySystem)
        #expect(!failure.canRetryAsAdministrator)
        #expect(!failure.isRetryable)
    }

    @Test func systemProtectedPaths() {
        #expect(ErrorClassifier.isSystemProtectedPath("/System/Library/CoreServices"))
        #expect(ErrorClassifier.isSystemProtectedPath("/usr/bin/tar"))
        #expect(ErrorClassifier.isSystemProtectedPath("/bin/ls"))
        #expect(ErrorClassifier.isSystemProtectedPath("/sbin"))
        #expect(!ErrorClassifier.isSystemProtectedPath("/usr/local/bin/tool"))
        #expect(!ErrorClassifier.isSystemProtectedPath("/System/Volumes/Data/Users/alex"))
        #expect(!ErrorClassifier.isSystemProtectedPath("/Users/alex/System"))
    }

    @Test func privacyProtectedPaths() {
        let home = "/Users/alex"
        #expect(ErrorClassifier.isPrivacyProtectedPath("/Users/alex/Documents/a.txt", homeDirectory: home))
        #expect(ErrorClassifier.isPrivacyProtectedPath("/Users/alex/Desktop", homeDirectory: home))
        #expect(ErrorClassifier.isPrivacyProtectedPath("/Users/alex/Library/Mobile Documents/x", homeDirectory: home))
        #expect(ErrorClassifier.isPrivacyProtectedPath("/Volumes/USB/a", homeDirectory: home))
        #expect(!ErrorClassifier.isPrivacyProtectedPath("/Users/alex/Music/a", homeDirectory: home))
        #expect(!ErrorClassifier.isPrivacyProtectedPath("/Users/alex/DocumentsOld/a", homeDirectory: home))
    }

    @Test func cloudFailuresAreReclassifiedFromTheProviderError() {
        let url = URL(fileURLWithPath: "/Users/alex/Library/CloudStorage/OneDrive/a.txt")
        let failure = ErrorClassifier.failure(errno: EIO, phase: .destinationWrite, url: url)
        let provider = NSError(domain: ProviderErrorCatalogue.fileProviderDomain, code: -1003)
        let reclassified = ErrorClassifier.reclassify(failure, providerError: provider)
        #expect(reclassified.error.kind == .cloudProvider(code: -1003))
        #expect(!reclassified.canRetryAsAdministrator)
        #expect(!reclassified.isRetryable)
        #expect(ErrorClassifier.reclassify(failure, providerError: nil) == failure)
    }

    @Test func anyErrorIsMappedThroughExplorerCore() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileReadNoSuchFileError, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))])
        let failure = ErrorClassifier.failure(for: error, phase: .sourceMetadataRead, url: URL(fileURLWithPath: "/tmp/a"))
        #expect(failure.error.kind == .notFound)
        let io = NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
        #expect(ErrorClassifier.failure(for: io, phase: .sourceMetadataRead, url: nil).error.kind == .corrupt)
    }

    @Test func ioCallsMapToPhases() {
        #expect(IOCall.readSource.phase == .sourceDataRead)
        #expect(IOCall.openSource.phase == .sourceMetadataRead)
        #expect(IOCall.write.phase == .destinationWrite)
        #expect(IOCall.fullFlush.phase == .destinationFlush)
        #expect(IOCall.renameSwap.phase == .rename)
        #expect(IOCall.trash.phase == .trash)
        #expect(IOCall.readSource.isSourceSide)
        #expect(!IOCall.write.isSourceSide)
        #expect(FileCopier.call(forCopyError: ENOSPC) == .write)
        #expect(FileCopier.call(forCopyError: EIO) == .readSource)
    }
}
