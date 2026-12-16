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
    ]
}
