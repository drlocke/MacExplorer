import Foundation

// Properties that MacExplorer features specify outside the Appendix C table. They follow the
// table's conventions (title key `property.<key>.title`, value set in PropertyEnumeration) and
// come after the Appendix C rows in `PropertyCatalog.all`.

extension PropertyCatalog {
    /// The keys of the supplementary properties, in table order.
    public static var supplementaryKeys: [PropertyKey] { supplementaryTable.map(\.key) }

    /// The supplementary descriptors.
    static let supplementaryTable: [PropertyDescriptor] = [
        // MAC-G020: the All Tags folder lists every tag with Name, Colour and Items.
        PropertyDescriptor(
            key: .tagColor,
            titleKey: locKey("property.tagColor.title"),
            valueType: .enumeration(.tagColor),
            tier: .t1,
            sources: [
                PropertySource(.virtualLocation, "VL(All Tags): the tag's colour from the tag registry (TagRegistryStore, MAC-G022)"),
            ],
            scope: .allTags,
            defaultWidth: 110,
            alignment: .leading,
            defaultSortAscending: true,
            isSortable: true,
            isGroupable: true,
            isFilterable: true,
            bucketKind: .distinct,
            canonicalName: nil,
            isMacExtra: true,
            enumeration: .enumeration(.tagColor),
            featureIDs: ["MAC-G020", "MAC-G022"]
        ),
        // DEV-206 … DEV-209: the lists of a disk space analysis.
        PropertyDescriptor(
            key: .storageSize,
            titleKey: locKey("property.storageSize.title"),
            valueType: .size,
            tier: .t1,
            sources: [
                PropertySource(.virtualLocation, "VL(Disk Space): the measured allocated size, with the contents of folders"),
            ],
            scope: .storage,
            defaultWidth: 100,
            alignment: .trailing,
            defaultSortAscending: false,
            isSortable: true,
            isGroupable: true,
            isFilterable: true,
            bucketKind: .size,
            canonicalName: nil,
            isMacExtra: true,
            featureIDs: ["DEV-206"]
        ),
        PropertyDescriptor(
            key: .storageShare,
            titleKey: locKey("property.storageShare.title"),
            valueType: .number(.percent),
            tier: .t1,
            sources: [
                PropertySource(.virtualLocation, "VL(Disk Space): the share in the space of the folder shown"),
            ],
            scope: .storage,
            defaultWidth: 150,
            alignment: .leading,
            defaultSortAscending: false,
            isSortable: true,
            isGroupable: false,
            isFilterable: false,
            bucketKind: nil,
            canonicalName: nil,
            isMacExtra: true,
            featureIDs: ["DEV-206"]
        ),
        PropertyDescriptor(
            key: .duplicateGroup,
            titleKey: locKey("property.duplicateGroup.title"),
            valueType: .string,
            tier: .t1,
            sources: [
                PropertySource(.virtualLocation, "VL(Disk Space): the files with the same contents, by the space they can free"),
            ],
            scope: .storage,
            defaultWidth: 150,
            alignment: .leading,
            defaultSortAscending: true,
            isSortable: false,
            isGroupable: true,
            isFilterable: false,
            bucketKind: .distinct,
            bucketValueTransform: .rankedLabel,
            canonicalName: nil,
            inChooseDetails: false,
            isMacExtra: true,
            featureIDs: ["DEV-208"]
        ),
        PropertyDescriptor(
            key: .duplicateStatus,
            titleKey: locKey("property.duplicateStatus.title"),
            valueType: .string,
            tier: .t1,
            sources: [
                PropertySource(.virtualLocation, "VL(Disk Space): whether the file stays"),
            ],
            scope: .storage,
            defaultWidth: 130,
            alignment: .leading,
            defaultSortAscending: true,
            isSortable: true,
            isGroupable: false,
            isFilterable: false,
            bucketKind: nil,
            canonicalName: nil,
            isMacExtra: true,
            featureIDs: ["DEV-209"]
        ),
    ]
}
