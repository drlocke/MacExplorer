import Foundation
import Testing
@testable import ExplorerCore

struct PropertyCatalogTests {
    private typealias F = CoreModelFixtures

    /// The repository copy of Appendix C (the catalog is checked against it when available).
    static let appendixURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/plan/appendix-c-properties.md")

    static var appendixRows: [[String]] {
        guard let text = try? String(contentsOf: appendixURL, encoding: .utf8) else { return [] }
        var rows: [[String]] = []
        var inTable = false
        for line in text.components(separatedBy: "\n") {
            if line.hasPrefix("### C.1.") { inTable = true }
            if line.hasPrefix("## C.2") { break }
            guard inTable, line.hasPrefix("| `") else { continue }
            rows.append(line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "|"))
                .components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) })
        }
        return rows
    }

    // MARK: Integrity

    @Test func everyGeneratedKeyHasExactlyOneDescriptorInTableOrder() {
        let keys = PropertyCatalog.keys
        #expect(keys.count == 204)
        #expect(Set(keys).count == keys.count)
        let generated = [
            PropertyKey.name, .fileName, .extension, .type, .kind, .perceivedType, .contentType, .uti, .size, .sizeOnDisk,
        ]
        #expect(Array(keys.prefix(10)) == generated)
        // The Appendix C rows end with libraryLocation; the supplementary properties follow.
        #expect(keys[keys.count - PropertyCatalog.supplementaryKeys.count - 1] == .libraryLocation)
        #expect(PropertyCatalog.supplementaryKeys == [.tagColor, .storageSize, .storageShare, .duplicateGroup, .duplicateStatus])
        #expect(keys.suffix(PropertyCatalog.supplementaryKeys.count) == PropertyCatalog.supplementaryKeys[...])
        for key in keys { #expect(PropertyCatalog.descriptor(for: key)?.key == key) }
        #expect(PropertyCatalog.descriptor(for: PropertyKey("noSuchProperty")) == nil)
    }

    @Test(.enabled(if: !PropertyCatalogTests.appendixRows.isEmpty, "Appendix C is part of the repository checkout"))
    func catalogMatchesAppendixC() throws {
        let rows = Self.appendixRows
        let appendixDescriptors = PropertyCatalog.all.filter { !PropertyCatalog.supplementaryKeys.contains($0.key) }
        #expect(rows.count == appendixDescriptors.count)
        for (row, descriptor) in zip(rows, appendixDescriptors) {
            #expect(row[0] == "`\(descriptor.key.rawValue)`")
            let widthCell = row[5]
            if widthCell != "—" {
                let parts = widthCell.split(separator: " ")
                // The catalog keeps the appendix width unless it measured a wider one (PropertyCatalog+Widths).
                let appendixWidth = try #require(Double(String(parts[0])))
                #expect(PropertyCatalog.appendixWidth(of: descriptor.key) == appendixWidth, "\(descriptor.key)")
                #expect(descriptor.defaultWidth == PropertyCatalog.measuredDefaultWidths[descriptor.key] ?? appendixWidth, "\(descriptor.key)")
                let alignment: PropertyAlignment = parts[1] == "R" ? .trailing : (parts[1] == "C" ? .center : .leading)
                #expect(alignment == descriptor.alignment, "\(descriptor.key)")
            }
            let flags = Array(row[6])
            #expect((flags[0] != "–") == descriptor.isSortable, "\(descriptor.key)")
            #expect((flags[0] != "↓") == descriptor.defaultSortAscending, "\(descriptor.key)")
            #expect((flags[1] == "G") == descriptor.isGroupable, "\(descriptor.key)")
            #expect((flags[2] == "F") == descriptor.isFilterable, "\(descriptor.key)")
            #expect((row[7] == "—") == (descriptor.bucketKind == nil), "\(descriptor.key)")
            if let tier = row[4].firstMatch(of: /^T([0-3])/) {
                #expect(descriptor.tier.rawValue == Int(tier.1), "\(descriptor.key)")
            }
            if let canonical = row[8].firstMatch(of: /System\.[A-Za-z0-9.]+/) {
                #expect(descriptor.canonicalName == String(canonical.0), "\(descriptor.key)")
            }
        }
    }

    @Test func everyDescriptorHasEnglishAndGermanTitles() {
        for descriptor in PropertyCatalog.all {
            let english = LocalizationOverride.withLanguage("en") { descriptor.title }
            let german = LocalizationOverride.withLanguage("de") { descriptor.title }
            #expect(!english.isEmpty && english != descriptor.titleKey, "\(descriptor.key)")
            #expect(!german.isEmpty && german != descriptor.titleKey, "\(descriptor.key)")
            #expect(descriptor.titleKey == "property.\(descriptor.key.rawValue).title")
        }
    }

    @Test(arguments: [
        (PropertyKey.name, "Name", "Name"), (.dateModified, "Date modified", "Änderungsdatum"), (.type, "Type", "Typ"),
        (.size, "Size", "Größe"), (.track, "#", "Nr."), (.artist, "Contributing artists", "Mitwirkende Interpreten"),
        (.duration, "Length", "Länge"), (.itemCount, "Items", "Objekte"), (.percentFull, "%\u{00A0}Full", "Belegt (%)"),
        (.altitude, "Altitude", "Höhe (GPS)"), (.mountPoint, "Mount point", "Aktivierungspunkt"), (.cloudStatus, "Status", "Status"),
        (.dateAccessed, "Date accessed", "Zugriffsdatum"), (.sharingStatus, "Sharing status", "Teilen-Status"),
    ])
    func titles(key: PropertyKey, english: String, german: String) throws {
        let descriptor = try #require(PropertyCatalog.descriptor(for: key))
        #expect(LocalizationOverride.withLanguage("en") { descriptor.title } == english)
        #expect(LocalizationOverride.withLanguage("de") { descriptor.title } == german)
    }

    @Test func titleVariants() throws {
        let type = try #require(PropertyCatalog.descriptor(for: .type))
        #expect(LocalizationOverride.withLanguage("en") { type.title(in: .trash) } == "Item type")
        #expect(LocalizationOverride.withLanguage("de") { type.title(in: .propertiesDetails) } == "Objekttyp")
        #expect(LocalizationOverride.withLanguage("en") { type.title(in: .column) } == "Type")
        let folderPath = try #require(PropertyCatalog.descriptor(for: .folderPath))
        #expect(LocalizationOverride.withLanguage("en") { folderPath.title(in: .detailsPane) } == "Location")
        #expect(LocalizationOverride.withLanguage("de") { folderPath.title(in: .propertiesGeneral) } == "Ort")
        let version = try #require(PropertyCatalog.descriptor(for: .version))
        #expect(LocalizationOverride.withLanguage("en") { version.title(in: .propertiesDetails) } == "Version number")
    }

    @Test func spotChecksOfTheTable() throws {
        let name = try #require(PropertyCatalog.descriptor(for: .name))
        #expect(name.defaultWidth == 250 && name.alignment == .leading && name.defaultSortAscending && name.bucketKind == .alphabetic)
        #expect(name.tier == .t0 && name.writer == .rename && name.canonicalName == "System.ItemNameDisplay")
        let size = try #require(PropertyCatalog.descriptor(for: .size))
        #expect(size.defaultWidth == 100 && size.alignment == .trailing && !size.defaultSortAscending && size.bucketKind == .size)
        #expect(size.valueType == .size && size.spotlightAttributes.contains("kMDItemFSSize"))
        let cloud = try #require(PropertyCatalog.descriptor(for: .cloudStatus))
        #expect(cloud.defaultWidth == 56 && cloud.alignment == .center && cloud.scope == .cloud && cloud.bucketKind == .fixedOrder)
        let group = try #require(PropertyCatalog.descriptor(for: .thisMacGroup))
        #expect(!group.inChooseDetails && !group.isSortable && group.isGroupable)
        let date = try #require(PropertyCatalog.descriptor(for: .date))
        #expect(date.bucketKind == .relativeDate && date.additionalBucketKinds == [.month, .day])
        let tags = try #require(PropertyCatalog.descriptor(for: .tags))
        #expect(tags.bucketKind == .multiValue && tags.isMultiValued && tags.writer == .finderTags)
        let whereFrom = try #require(PropertyCatalog.descriptor(for: .whereFrom))
        #expect(whereFrom.bucketValueTransform == .hostOfFirstURL && whereFrom.isMacExtra)
        let kind = try #require(PropertyCatalog.descriptor(for: .kind))
        #expect(kind.valueType == .enumeration(.kind) && kind.isMultiValued && kind.enumeration?.values.count == 23)
        let path = try #require(PropertyCatalog.descriptor(for: .path))
        #expect(path.valueType == .path && path.isSortable && !path.isGroupable && !path.isFilterable)
        let volumes = PropertyCatalog.descriptors(in: .volumes).map(\.key)
        #expect(volumes == [.totalSize, .freeSpace, .percentFull, .fileSystem, .encryptionStatus, .isReadOnly, .mountPoint, .device, .protocol, .volumeUUID, .purgeableSpace, .thisMacGroup])
    }

    @Test func thisMacColumnsAreSortableAndPartlyGroupable() throws {
        for key in [PropertyKey.fileSystem, .percentFull, .mountPoint, .device, .protocol, .encryptionStatus, .isReadOnly, .volumeUUID, .purgeableSpace] {
            let descriptor = try #require(PropertyCatalog.descriptor(for: key))
            #expect(descriptor.isSortable, "\(key)")
        }
        for key in [PropertyKey.fileSystem, .protocol, .encryptionStatus, .isReadOnly] {
            let descriptor = try #require(PropertyCatalog.descriptor(for: key))
            #expect(descriptor.isGroupable && descriptor.isFilterable, "\(key)")
        }
    }

    @Test func everyBucketKindHasLabels() {
        LocalizationOverride.withLanguage("de") {
            #expect(GroupBucket.RelativeDate.allCases.allSatisfy { !$0.label.hasPrefix("bucket.") })
            #expect(GroupBucket.SizeRange.allCases.allSatisfy { !$0.label().hasPrefix("bucket.") && !$0.label(units: .decimal).hasPrefix("bucket.") })
            #expect(GroupBucket.DurationRange.allCases.allSatisfy { !$0.label.hasPrefix("bucket.") })
            #expect(GroupBucket.Rating.allCases.allSatisfy { !$0.label.hasPrefix("bucket.") })
            #expect([GroupBucket.NameRange.digits, .aToH, .iToP, .qToZ, .other].allSatisfy { !$0.label.hasPrefix("bucket.") })
            #expect(!GroupBucket.unspecified(.distinct).label.hasPrefix("bucket."))
            for id in PropertyEnumID.allCases {
                let enumeration = PropertyEnumeration.enumeration(id)
                #expect(!enumeration.values.isEmpty, "\(id)")
                for value in enumeration.values { #expect(value.label != value.labelKey, "\(id).\(value.id)") }
            }
        }
    }

    @Test func enumerationPropertiesHaveTheirValueSets() {
        for descriptor in PropertyCatalog.all {
            if case .enumeration(let id) = descriptor.valueType {
                #expect(descriptor.enumeration?.id == id, "\(descriptor.key)")
            } else {
                #expect(descriptor.enumeration == nil, "\(descriptor.key)")
            }
        }
    }

    @Test func explicitAQSKeywordsAreUniquePerLanguage() {
        let shared: Set<String> = ["by", "von"]
        for language in ["en", "de"] {
            let index = PropertyCatalog.explicitAQSKeywords(language: language)
            for (keyword, keys) in index where keys.count > 1 {
                #expect(shared.contains(keyword), "\(language): \(keyword) → \(keys)")
            }
        }
        let german = PropertyCatalog.explicitAQSKeywords(language: "de")
        #expect(german["größe"] == [.size] && german["groesse"] == [.size] && german["size"] == [.size])
        #expect(german["gpshöhe"] == [.altitude])
        #expect(Set(german["von"] ?? []) == [.authors, .artist, .from])
        let english = PropertyCatalog.explicitAQSKeywords(language: "en")
        #expect(english["größe"] == nil)
        #expect(Set(english["by"] ?? []) == [.authors, .artist])
    }

    /// AQSKeywordTable is the single source of AQS aliases: the catalog reads its aliases from
    /// there, and both tables describe the same properties with the same canonical names.
    @Test func aqsAliasesComeFromTheKeywordTable() {
        #expect(PropertyCatalog.keys == AQSKeywordTable.propertyRows.map(\.key), "one keyword row per catalog row, same order")
        for descriptor in PropertyCatalog.all {
            let key = descriptor.key
            #expect(AQSKeywordTable.hasPropertyRow(for: key), "\(key)")
            #expect(descriptor.aqsAliases == AQSKeywordTable.explicitAliases(for: key, language: .english), "\(key)")
            #expect(descriptor.canonicalName == AQSKeywordTable.canonicalName(for: key), "\(key)")
            LocalizationOverride.withLanguage("de") {
                #expect(descriptor.localizedAQSAliases == AQSKeywordTable.explicitAliases(for: key, language: .german), "\(key)")
            }
            LocalizationOverride.withLanguage("en") {
                #expect(descriptor.localizedAQSAliases == descriptor.aqsAliases, "\(key)")
            }
        }
        LocalizationOverride.withLanguage("de") {
            #expect(PropertyCatalog.descriptor(for: .size)?.localizedAQSAliases == ["size", "größe", "groesse"])
        }
    }

    /// Every alias of the index resolves to the same properties through the AQS parser tables.
    @Test func explicitKeywordsResolveThroughAQS() {
        for (language, identifier) in [(AQSKeywordTable.Language.english, "en"), (.german, "de")] {
            for (keyword, keys) in PropertyCatalog.explicitAQSKeywords(language: identifier) {
                guard case .properties(let resolved, _)? = AQSKeywordTable.resolve(keyword, language: language) else {
                    Issue.record("\(keyword) does not resolve")
                    continue
                }
                #expect(Set(keys).isSubset(of: Set(resolved)), "\(identifier): \(keyword)")
            }
        }
    }

    /// The AQS value type of a property agrees with the catalog value type.
    @Test func aqsValueTypesMatchCatalogValueTypes() {
        for descriptor in PropertyCatalog.all {
            guard let aqs = AQSKeywordTable.valueType(of: descriptor.key) else { continue }
            let compatible: Bool = switch (descriptor.valueType, aqs) {
            case (.size, .size), (.date, .date), (.duration, .duration), (.rating, .rating), (.bool, .bool),
                 (.dimensions, .dimensions), (.list, .list), (.number, .number), (.enumeration(.kind), .kind),
                 (.enumeration, .enumeration), (.string, .string), (.path, .string), (.version, .string),
                 (.string, .list), (.number, .string), (.enumeration, .string), (.string, .enumeration): true
            default: false
            }
            #expect(compatible, "\(descriptor.key): \(descriptor.valueType) vs \(aqs)")
        }
    }

    @Test func customDescriptorsKeepTheirAliases() {
        let custom = PropertyDescriptor(
            key: PropertyKey(rawValue: "kMDItemCustom"), titleKey: "custom", valueType: .string, tier: .t2, sources: [],
            scope: .fileItems, defaultWidth: 100, alignment: .leading, defaultSortAscending: true, isSortable: true,
            isGroupable: false, isFilterable: false, bucketKind: nil, canonicalName: nil, aqsAliases: ["custom"]
        )
        #expect(custom.aqsAliases == ["custom"])
        #expect(custom.localizedAQSAliases == ["custom"])
        let derived = PropertyDescriptor(
            key: .size, titleKey: "size", valueType: .size, tier: .t0, sources: [], scope: .fileItems, defaultWidth: 90,
            alignment: .trailing, defaultSortAscending: false, isSortable: true, isGroupable: true, isFilterable: true,
            bucketKind: .size, canonicalName: "System.Size"
        )
        #expect(derived.aqsAliases == ["size"], "aliases default to the keyword table")
    }

    @Test func canonicalNamesResolveCaseInsensitively() {
        #expect(PropertyCatalog.descriptor(forCanonicalName: "System.Size")?.key == .size)
        #expect(PropertyCatalog.descriptor(forCanonicalName: "system.fileextension")?.key == .extension)
        #expect(PropertyCatalog.descriptor(forCanonicalName: "System.ItemDate")?.key == .date)
        #expect(PropertyCatalog.descriptor(forCanonicalName: "System.Volume.BitLockerProtection")?.key == .encryptionStatus)
        #expect(PropertyCatalog.descriptor(forCanonicalName: "System.Volume.BitLockerProtection")?.isCanonicalNameUnverified == true)
        #expect(PropertyCatalog.descriptor(forCanonicalName: "System.Contact.Birthday") == nil)
    }

    @Test func everySourceMapsToAPackage() {
        let packages: Set<String> = ["ExplorerFileSystem", "ExplorerSearch", "ExplorerSystem", "ExplorerStores", "ExplorerCore", "ExplorerModel"]
        for descriptor in PropertyCatalog.all {
            #expect(!descriptor.sources.isEmpty, "\(descriptor.key)")
            for source in descriptor.sources { #expect(packages.contains(source.provider.owningPackage)) }
        }
        #expect(PropertyCatalog.descriptor(for: .title)?.sources.map(\.provider) == [.spotlight, .pdfKit, .officeOpenXML, .avFoundation, .imageIO])
    }

    @Test func sectionsAndPaneTitles() throws {
        let rating = try #require(PropertyCatalog.descriptor(for: .rating))
        #expect(rating.detailsPaneSections == [.general] && rating.propertiesSections == [.description])
        let size = try #require(PropertyCatalog.descriptor(for: .size))
        #expect(size.propertiesGeneralField == "size" && size.detailsPaneSections == [.header, .general])
        let owner = try #require(PropertyCatalog.descriptor(for: .owner))
        #expect(owner.isInPropertiesSecurity)
        LocalizationOverride.withLanguage("de") {
            #expect(DetailsPaneSection.trash.title == "Papierkorbobjekt")
            #expect(DetailsPaneSection.sharing.title == "Teilen und Synchronisierung")
            #expect(PropertiesDetailsSection.spotlight.title == "Weitere (Spotlight)")
        }
        #expect(PropertiesDetailsSection.allCases.map(\.code) == ["Desc", "Orig", "Cont", "Img", "Cam", "AdvP", "GPS", "Med", "Aud", "Vid", "File", "Mac", "Spot"])
    }

    // MARK: Choose Details (C.0.5)

    @Test func chooseDetailsListsCheckedColumnsFirstThenAlphabetically() {
        LocalizationOverride.withLanguage("en") {
            let list = PropertyCatalog.chooseDetailsList(for: .folder(F.root), checked: [.name, .size, .dateModified], locale: F.enUS)
            #expect(Array(list.prefix(3).map(\.key)) == [.name, .size, .dateModified])
            let rest = list.dropFirst(3).map(\.title)
            #expect(rest == NaturalCompare(locale: F.enUS).sorted(rest))
            #expect(!list.contains { $0.key == .cloudStatus || $0.key == .totalSize || $0.key == .thisMacGroup || $0.key == .originalLocation })
            let keys = Set(list.map(\.key))
            #expect(keys.isSuperset(of: [.dateAdded, .dateLastOpened, .whereFrom, .sizeOnDisk, .permissions, .group, .uti, .itemCount]))
        }
    }

    @Test func chooseDetailsDependsOnTheLocation() {
        let cloud = PropertyCatalog.chooseDetailsList(for: .folder(F.root), context: .init(isCloudFolder: true)).map(\.key)
        #expect(cloud.contains(.cloudStatus) && cloud.contains(.availabilityStatus))
        let git = PropertyCatalog.chooseDetailsList(for: .folder(F.root), context: .init(isInsideGitRepository: true)).map(\.key)
        #expect(git.contains(.gitStatus))
        let thisMac = Set(PropertyCatalog.chooseDetailsList(for: .thisMac).map(\.key))
        #expect(thisMac.isSuperset(of: [.name, .type, .totalSize, .freeSpace, .fileSystem]) && !thisMac.contains(.thisMacGroup))
        #expect(!thisMac.contains(.cameraModel))
        let trash = Set(PropertyCatalog.chooseDetailsList(for: .trash).map(\.key))
        #expect(trash.isSuperset(of: [.originalLocation, .dateDeleted]))
        let network = Set(PropertyCatalog.chooseDetailsList(for: .network).map(\.key))
        #expect(network.isSuperset(of: [.name, .type, .comments, .networkCategory, .workgroup]))
        let archive = Set(PropertyCatalog.chooseDetailsList(for: .archive(archiveURL: F.root, innerPath: "")).map(\.key))
        #expect(archive.isSuperset(of: [.compressedSize, .compressionRatio, .passwordProtected, .compressionMethod]))
        let search = Set(PropertyCatalog.chooseDetailsList(for: .search(SearchRequest(query: "x", scope: .home))).map(\.key))
        #expect(search.contains(.searchRank) && search.contains(.folder))
        let home = Set(PropertyCatalog.chooseDetailsList(for: .home).map(\.key))
        #expect(home.contains(.location))
        #expect(!Set(PropertyCatalog.chooseDetailsList(for: .folder(F.root)).map(\.key)).contains(.location))
    }

    // MARK: C.1.24

    @Test func windowsOnlyPropertiesAreNotOffered() {
        #expect(PropertyCatalog.unavailableWindowsProperties.count == 19)
        let titles = Set(LocalizationOverride.withLanguage("en") { PropertyCatalog.all.map { $0.title.lowercased() } })
        for name in ["birthday", "flag status", "episode name", "game rating", "offline status", "sensitivity", "shortcut key"] {
            #expect(!titles.contains(name), "\(name)")
        }
        #expect(PropertyCatalog.unavailableWindowsProperties.contains { $0.alternativeKeys.contains(.cloudStatus) })
    }

    // MARK: DEV-063, DEV-172

    @Test func availabilityStatusTexts() {
        let expectedEnglish = ["Always available on this device", "Available on this device", "Available when online", "Sync pending",
                               "Sync paused", "Sync error", "Conflict", "Excluded from sync"]
        let expectedGerman = ["Immer auf diesem Gerät verfügbar", "Auf diesem Gerät verfügbar", "Verfügbar, wenn online",
                              "Synchronisierung ausstehend", "Synchronisierung angehalten", "Synchronisierungsfehler", "Konflikt",
                              "Von der Synchronisierung ausgeschlossen"]
        let values = PropertyEnumeration.enumeration(.cloudStatus).values
        #expect(values.map(\.id) == ["pinned", "available", "cloudOnly", "syncing", "paused", "error", "conflict", "excluded"])
        #expect(LocalizationOverride.withLanguage("en") { values.map(\.label) } == expectedEnglish)
        #expect(LocalizationOverride.withLanguage("de") { values.map(\.label) } == expectedGerman)
        #expect(PropertyCatalog.descriptor(for: .availabilityStatus)?.defaultWidth == 270)
    }

    @Test func attributesLegendInBothLanguages() {
        let english = LocalizationOverride.withLanguage("en") { PropertyCatalog.attributesLegend }
        let german = LocalizationOverride.withLanguage("de") { PropertyCatalog.attributesLegend }
        #expect(english.hasPrefix("L Locked, H Hidden"))
        #expect(german.hasPrefix("L Geschützt, H Ausgeblendet"))
        let attributes = PropertyCatalog.descriptor(for: .attributes)
        #expect(attributes?.defaultWidth == 80 && attributes?.isSortable == true && attributes?.isFilterable == true)
    }
}
