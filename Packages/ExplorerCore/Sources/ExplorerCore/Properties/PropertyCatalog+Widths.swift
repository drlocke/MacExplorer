import Foundation

// Default column widths measured against the formatted values (VIEW-027, D-22).
//
// Appendix C §C.1 gives Windows' nominal widths. At MacExplorer's default Details font (13 pt,
// monospaced digits) with the value cell's 12 pt of padding, some of them truncate the texts
// they must show: the Windows date "12/28/2026 10:58 PM" needs 148 pt (D-22), the Finder kind
// „Reines Textdokument“ 142 pt, "Calculating…" 91 pt, and several enumeration labels („Gespeicherte
// Suche“, „Nicht verschlüsselt“) more than their column. The catalog therefore uses the widths
// below, each the smallest multiple of 10 pt that fits the widest English and German text of
// the column (verified by ColumnWidthFitTests). The appendix widths stay in `appendixTable`.
//
// These widths apply to columns added through the header menu or Choose Details. The built-in
// template columns keep the exact widths of the Appendix C §C.2 tables (VIEW-020, DEV-004,
// DEV-098; FolderTemplates and PropertyCatalog.defaultView(for:)).

extension PropertyCatalog {
    /// The widths that replace the appendix widths, by property.
    static let measuredDefaultWidths: [PropertyKey: Double] = {
        var widths: [PropertyKey: Double] = [:]
        // Dates (D-22): the widest English short date and time "12/28/2026 10:58 PM".
        for key in [PropertyKey.dateModified, .dateCreated, .dateAccessed, .dateAdded, .dateLastOpened, .dateAttributesChanged,
                    .date, .dateDownloaded, .contentCreated, .dateLastSaved, .lastPrinted, .dateTaken, .dateReleased,
                    .mediaCreated, .dateSent, .dateReceived, .gitLastCommitDate, .dateDeleted] {
            widths[key] = 150
        }
        // Sizes: "1,023 bytes", "Calculating…" and "1,048,575 KB" (always in KB).
        for key in [PropertyKey.size, .sizeOnDisk, .totalSize, .freeSpace, .purgeableSpace, .compressedSize] {
            widths[key] = 100
        }
        // Type: the everyday Finder kinds („Reines Textdokument“, „Windows-Verknüpfung“,
        // „Freigegebener Ordner“, „Externer Datenträger“).
        widths[.type] = 160
        // Enumerations: the longest label of the value set in English and German.
        widths[.kind] = 140
        widths[.perceivedType] = 120
        widths[.linkStatus] = 100
        widths[.compression] = 120
        widths[.orientation] = 150
        widths[.meteringMode] = 190
        widths[.flashMode] = 200
        widths[.lightSource] = 190
        widths[.photometricInterpretation] = 130
        widths[.availabilityStatus] = 270
        widths[.gitStatus] = 180
        widths[.encryptionStatus] = 130
        widths[.networkCategory] = 150
        return widths
    }()

    /// Every descriptor in table order with the measured default widths applied: the Appendix C
    /// rows, then the supplementary properties of MacExplorer features (PropertyCatalog+Supplementary).
    static let table: [PropertyDescriptor] = appendixTable.map { descriptor in
        measuredDefaultWidths[descriptor.key].map { descriptor.withDefaultWidth($0) } ?? descriptor
    } + supplementaryTable

    /// The Appendix C width of a property (before the measured widths), `nil` for keys that are
    /// not in the catalog.
    static func appendixWidth(of key: PropertyKey) -> Double? {
        appendixTable.first { $0.key == key }?.defaultWidth
    }
}
