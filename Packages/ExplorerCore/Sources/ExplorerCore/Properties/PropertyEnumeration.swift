import Foundation

/// The identity of an enumeration value set (the closed sets of Appendix C §C.1).
public enum PropertyEnumID: String, Hashable, Sendable, CaseIterable, Codable {
    /// Windows kinds (`kind`, SRCH-051).
    case kind
    /// Perceived types (`System.PerceivedType`).
    case perceivedType
    /// Link status of aliases and symbolic links.
    case linkStatus
    /// Image compression.
    case compression
    /// Image resolution unit.
    case resolutionUnit
    /// Image orientation (EXIF).
    case orientation
    /// Camera metering mode.
    case meteringMode
    /// Camera flash mode.
    case flashMode
    /// Camera contrast setting.
    case contrast
    /// Camera light source.
    case lightSource
    /// Camera exposure program.
    case exposureProgram
    /// Camera saturation setting.
    case saturation
    /// Camera sharpness setting.
    case sharpness
    /// Camera white balance.
    case whiteBalance
    /// TIFF photometric interpretation.
    case photometricInterpretation
    /// Video orientation.
    case videoOrientation
    /// Executable architectures (Apple silicon, Intel, universal).
    case architecture
    /// Shared by `cloudStatus` (icon) and `availabilityStatus` (text) (C.1.16).
    case cloudStatus
    /// Sharing status.
    case sharingStatus
    /// Git status (DEV-124).
    case gitStatus
    /// Volume encryption status.
    case encryptionStatus
    /// The groups of This Mac.
    case thisMacGroup
    /// The categories of the Network location.
    case networkCategory
    /// The colour of a tag in the All Tags folder (MAC-G020), in Finder's colour order.
    case tagColor
}

/// The declared value set of an enumeration property.
///
/// Enumeration values are stored in `PropertyValue.string(<value id>)` (multi-valued `kind`:
/// `PropertyValue.strings`). Sorting, grouping and filtering use the declared order of
/// ``values`` (Appendix C §C.3.9); formatting uses the localized labels.
public struct PropertyEnumeration: Hashable, Sendable {
    /// One declared value.
    public struct Value: Hashable, Sendable, Identifiable {
        /// The stable identifier stored in property values ("pinned", "rotate90", …).
        public let id: String
        /// The String Catalog key of the label.
        public let labelKey: String

        /// A value.
        public init(id: String, labelKey: String) {
            self.id = id
            self.labelKey = labelKey
        }

        /// The localized label in the current UI language.
        public var label: String { locDynamic(labelKey) }
    }

    /// The enumeration.
    public let id: PropertyEnumID
    /// The values in declared order.
    public let values: [Value]

    /// An enumeration.
    public init(id: PropertyEnumID, values: [Value]) {
        self.id = id
        self.values = values
    }

    /// The value set of `id`.
    public static func enumeration(_ id: PropertyEnumID) -> PropertyEnumeration {
        PropertyEnumeration(id: id, values: table[id] ?? [])
    }

    /// The position of a value in the declared order, `nil` for unknown identifiers.
    public func index(of valueID: String) -> Int? {
        values.firstIndex { $0.id == valueID }
    }

    /// The localized label of a value, `nil` for unknown identifiers.
    public func label(for valueID: String) -> String? {
        values.first { $0.id == valueID }?.label
    }

    /// Whether `valueID` is a declared value.
    public func contains(_ valueID: String) -> Bool { index(of: valueID) != nil }
}

// MARK: - Decoders for raw metadata values

/// Pure decoders from raw metadata codes (EXIF, TIFF, AVFoundation, cloud keys) to the value
/// identifiers of the enumerations, shared by the metadata providers and the tests so every
/// package stores the same identifiers.
public extension PropertyEnumeration {
    /// EXIF/TIFF `Orientation` 1–8.
    static func orientationID(exifValue: Int) -> String? {
        switch exifValue {
        case 1: "normal"
        case 2: "flipHorizontal"
        case 3: "rotate180"
        case 4: "flipVertical"
        case 5: "transpose"
        case 6: "rotate90"
        case 7: "transverse"
        case 8: "rotate270"
        default: nil
        }
    }

    /// Whether an EXIF orientation swaps width and height (5–8).
    static func orientationSwapsDimensions(exifValue: Int) -> Bool { (5...8).contains(exifValue) }

    /// EXIF `MeteringMode`.
    static func meteringModeID(exifValue: Int) -> String? {
        switch exifValue {
        case 0: "unknown"
        case 1: "average"
        case 2: "centerWeightedAverage"
        case 3: "spot"
        case 4: "multiSpot"
        case 5: "pattern"
        case 6: "partial"
        case 255: "other"
        default: nil
        }
    }

    /// EXIF `Flash` bit field: bit 0 fired, bits 3–4 mode (1 compulsory on, 2 compulsory off,
    /// 3 auto), bit 5 no flash function, bit 6 red-eye reduction. The strobe-return bits are not
    /// shown (Windows shows them only in rare cases).
    static func flashModeID(exifValue: Int) -> String {
        let fired = exifValue & 0x01 != 0
        let mode = (exifValue >> 3) & 0x03
        let noFunction = exifValue & 0x20 != 0
        let redEye = exifValue & 0x40 != 0
        if noFunction && !fired { return "noFlashFunction" }
        switch (fired, mode, redEye) {
        case (true, 1, false): return "flashCompulsory"
        case (true, 1, true): return "flashCompulsoryRedEye"
        case (true, 3, false): return "flashAuto"
        case (true, 3, true): return "flashAutoRedEye"
        case (true, _, true): return "flashRedEye"
        case (true, _, false): return "flash"
        case (false, 1, _), (false, 2, _): return "noFlashCompulsory"
        case (false, 3, _): return "noFlashAuto"
        default: return "noFlash"
        }
    }

    /// EXIF `Contrast` and `Sharpness` (0 normal, 1 soft, 2 hard).
    static func contrastID(exifValue: Int) -> String? {
        switch exifValue {
        case 0: "normal"
        case 1: "soft"
        case 2: "hard"
        default: nil
        }
    }

    /// EXIF `Sharpness` (same codes as `Contrast`).
    static func sharpnessID(exifValue: Int) -> String? { contrastID(exifValue: exifValue) }

    /// EXIF `Saturation` (0 normal, 1 low, 2 high).
    static func saturationID(exifValue: Int) -> String? {
        switch exifValue {
        case 0: "normal"
        case 1: "low"
        case 2: "high"
        default: nil
        }
    }

    /// EXIF `WhiteBalance` (0 auto, 1 manual).
    static func whiteBalanceID(exifValue: Int) -> String? {
        switch exifValue {
        case 0: "auto"
        case 1: "manual"
        default: nil
        }
    }

    /// EXIF `LightSource`.
    static func lightSourceID(exifValue: Int) -> String? {
        switch exifValue {
        case 0: "unknown"
        case 1: "daylight"
        case 2: "fluorescent"
        case 3: "tungsten"
        case 4: "flash"
        case 9: "fineWeather"
        case 10: "cloudyWeather"
        case 11: "shade"
        case 12: "daylightFluorescent"
        case 13: "dayWhiteFluorescent"
        case 14: "coolWhiteFluorescent"
        case 15: "whiteFluorescent"
        case 17: "standardLightA"
        case 18: "standardLightB"
        case 19: "standardLightC"
        case 20: "d55"
        case 21: "d65"
        case 22: "d75"
        case 23: "d50"
        case 24: "isoStudioTungsten"
        case 255: "other"
        default: nil
        }
    }

    /// EXIF `ExposureProgram`.
    static func exposureProgramID(exifValue: Int) -> String? {
        switch exifValue {
        case 0: "notDefined"
        case 1: "manual"
        case 2: "normal"
        case 3: "aperturePriority"
        case 4: "shutterPriority"
        case 5: "creative"
        case 6: "action"
        case 7: "portrait"
        case 8: "landscape"
        default: nil
        }
    }

    /// TIFF `PhotometricInterpretation`.
    static func photometricInterpretationID(tiffValue: Int) -> String? {
        switch tiffValue {
        case 0: "whiteIsZero"
        case 1: "blackIsZero"
        case 2: "rgb"
        case 3: "palette"
        case 4: "transparencyMask"
        case 5: "cmyk"
        case 6: "yCbCr"
        case 8: "cieLab"
        default: nil
        }
    }

    /// TIFF `Compression`.
    static func compressionID(tiffValue: Int) -> String? {
        switch tiffValue {
        case 1: "uncompressed"
        case 2: "ccittRLE"
        case 3: "ccittGroup3"
        case 4: "ccittGroup4"
        case 5: "lzw"
        case 6, 7: "jpeg"
        case 8, 32946: "deflate"
        case 32773: "packBits"
        default: nil
        }
    }

    /// TIFF `ResolutionUnit` (1 none, 2 inch, 3 centimeter).
    static func resolutionUnitID(tiffValue: Int) -> String? {
        switch tiffValue {
        case 1: "none"
        case 2: "inch"
        case 3: "centimeter"
        default: nil
        }
    }

    /// A video track rotation in degrees (from `preferredTransform`), normalized to 0/90/180/270.
    static func videoOrientationID(degrees: Double) -> String {
        let normalized = (Int((degrees / 90).rounded()) % 4 + 4) % 4
        return ["rotate0", "rotate90", "rotate180", "rotate270"][normalized]
    }

    /// The `cloudStatus` / `availabilityStatus` value of a cloud item status.
    /// The `tagColor` value of a tag colour (MAC-G020): "red", "orange" … "gray", "none".
    static func tagColorID(_ color: TagColor) -> String {
        switch color {
        case .none: "none"
        case .gray: "gray"
        case .green: "green"
        case .purple: "purple"
        case .blue: "blue"
        case .yellow: "yellow"
        case .red: "red"
        case .orange: "orange"
        }
    }

    static func cloudStatusID(_ status: CloudItemStatus) -> String {
        switch status {
        case .cloudOnly: "cloudOnly"
        case .downloading, .uploading, .waitingToUpload: "syncing"
        case .downloaded: "available"
        case .pinned: "pinned"
        case .error: "error"
        case .paused: "paused"
        case .excluded: "excluded"
        }
    }

    /// The `architecture` value of a set of Mach-O architecture names ("arm64", "x86_64").
    static func architectureID(machOArchitectures: Set<String>) -> String? {
        let arm = machOArchitectures.contains { $0.hasPrefix("arm64") }
        let intel = machOArchitectures.contains { $0 == "x86_64" || $0 == "i386" }
        switch (arm, intel) {
        case (true, true): return "universal"
        case (true, false): return "appleSilicon"
        case (false, true): return "intel"
        case (false, false): return nil
        }
    }
}
