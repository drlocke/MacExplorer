import Foundation
import Testing
@testable import ExplorerCore

struct PropertyEnumerationTests {
    private typealias E = PropertyEnumeration

    @Test(arguments: [(1, "normal"), (2, "flipHorizontal"), (3, "rotate180"), (4, "flipVertical"), (5, "transpose"),
                      (6, "rotate90"), (7, "transverse"), (8, "rotate270")])
    func exifOrientations(value: Int, id: String) {
        #expect(E.orientationID(exifValue: value) == id)
        #expect(E.orientationSwapsDimensions(exifValue: value) == (value >= 5))
    }

    @Test func orientationLabels() {
        let enumeration = E.enumeration(.orientation)
        #expect(LocalizationOverride.withLanguage("en") { enumeration.label(for: "rotate90") } == "Rotate 90°")
        #expect(LocalizationOverride.withLanguage("de") { enumeration.label(for: "flipHorizontal") } == "Horizontal gespiegelt")
        #expect(E.orientationID(exifValue: 9) == nil)
    }

    @Test(arguments: [(0x00, "noFlash"), (0x01, "flash"), (0x05, "flash"), (0x09, "flashCompulsory"), (0x10, "noFlashCompulsory"),
                      (0x18, "noFlashAuto"), (0x19, "flashAuto"), (0x20, "noFlashFunction"), (0x41, "flashRedEye"),
                      (0x49, "flashCompulsoryRedEye"), (0x59, "flashAutoRedEye"), (0x58, "noFlashAuto")])
    func exifFlashBits(value: Int, id: String) {
        #expect(E.flashModeID(exifValue: value) == id)
        #expect(E.enumeration(.flashMode).contains(id))
    }

    @Test func otherExifAndTiffDecoders() {
        #expect(E.meteringModeID(exifValue: 2) == "centerWeightedAverage")
        #expect(E.meteringModeID(exifValue: 255) == "other")
        #expect(E.contrastID(exifValue: 1) == "soft")
        #expect(E.sharpnessID(exifValue: 2) == "hard")
        #expect(E.saturationID(exifValue: 2) == "high")
        #expect(E.whiteBalanceID(exifValue: 1) == "manual")
        #expect(E.lightSourceID(exifValue: 21) == "d65")
        #expect(E.exposureProgramID(exifValue: 3) == "aperturePriority")
        #expect(E.photometricInterpretationID(tiffValue: 6) == "yCbCr")
        #expect(E.compressionID(tiffValue: 5) == "lzw")
        #expect(E.compressionID(tiffValue: 7) == "jpeg")
        #expect(E.resolutionUnitID(tiffValue: 2) == "inch")
        #expect(LocalizationOverride.withLanguage("de") { E.enumeration(.resolutionUnit).label(for: "centimeter") } == "Zentimeter")
        #expect(LocalizationOverride.withLanguage("de") { E.enumeration(.compression).label(for: "uncompressed") } == "Unkomprimiert")
    }

    @Test(arguments: [(0.0, "rotate0"), (90, "rotate90"), (-90, "rotate270"), (180, "rotate180"), (270, "rotate270"), (359, "rotate0")])
    func videoOrientation(degrees: Double, id: String) {
        #expect(E.videoOrientationID(degrees: degrees) == id)
    }

    @Test func cloudAndArchitectureDecoders() {
        #expect(E.cloudStatusID(.cloudOnly) == "cloudOnly")
        #expect(E.cloudStatusID(.downloading(progress: nil)) == "syncing")
        #expect(E.cloudStatusID(.uploading(progress: 0.5)) == "syncing")
        #expect(E.cloudStatusID(.waitingToUpload) == "syncing", "waiting to upload sorts, groups and filters as Sync pending")
        #expect(E.cloudStatusID(.downloaded) == "available")
        #expect(E.cloudStatusID(.pinned) == "pinned")
        #expect(E.cloudStatusID(.excluded) == "excluded")
        #expect(E.architectureID(machOArchitectures: ["arm64", "x86_64"]) == "universal")
        #expect(E.architectureID(machOArchitectures: ["arm64e"]) == "appleSilicon")
        #expect(E.architectureID(machOArchitectures: ["x86_64"]) == "intel")
        #expect(E.architectureID(machOArchitectures: []) == nil)
    }

    @Test func fixedOrderEnumerations() {
        #expect(E.enumeration(.thisMacGroup).values.map(\.id) == ["folders", "devicesAndDrives", "networkLocations"])
        #expect(LocalizationOverride.withLanguage("de") { E.enumeration(.thisMacGroup).values.map(\.label) } == ["Ordner", "Geräte und Laufwerke", "Netzwerkadressen"])
        #expect(E.enumeration(.networkCategory).values.map(\.id) == ["computer", "mediaDevices", "networkInfrastructure", "printers", "scanners", "otherDevices"])
        #expect(E.enumeration(.gitStatus).values.map(\.id) == ["mergeConflict", "untracked", "added", "staged", "stagedRenamed", "modified", "renamed"])
        #expect(LocalizationOverride.withLanguage("de") { E.enumeration(.sharingStatus).values.map(\.label) } == ["Geteilt", "Mit dir geteilt"])
        #expect(E.enumeration(.gitStatus).index(of: "modified") == 5)
        #expect(E.enumeration(.gitStatus).index(of: "unknown") == nil)
    }
}
