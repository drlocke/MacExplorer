import Foundation
import UniformTypeIdentifiers

// Per-type property lists of Appendix C §C.2.4: which properties the details pane, info tips,
// Tiles and Content show for an item, by item family.

public extension PropertyCatalog {
    /// The item families of Appendix C §C.2.4, in their matching order (the first match wins).
    enum ItemFamily: String, Hashable, Sendable, CaseIterable {
        case volume
        case networkHost
        case trashItem
        case archiveEntry
        case folder
        case application
        case link
        case internetShortcut
        case image
        case video
        case audio
        case pdf
        case officeDocument
        case mail
        case text
        case otherFile

        /// Whether the family extends the "Any file" lists.
        public var extendsAnyFile: Bool {
            switch self {
            case .image, .video, .audio, .pdf, .officeDocument, .mail, .text, .otherFile: true
            default: false
            }
        }
    }

    /// One section of the details pane with the properties it shows, in order.
    struct DetailsPaneGroup: Hashable, Sendable {
        /// The section.
        public let section: DetailsPaneSection
        /// The properties of the section, in display order.
        public let keys: [PropertyKey]

        /// A section with its properties.
        public init(_ section: DetailsPaneSection, _ keys: [PropertyKey]) {
            self.section = section
            self.keys = keys
        }
    }

    /// The property lists of one family.
    struct FamilyProperties: Hashable, Sendable {
        /// Details pane sections in display order (empty values are omitted by the pane unless editable).
        public let detailsPane: [DetailsPaneGroup]
        /// Info tip lines ("Title: value").
        public let infoTip: [PropertyKey]
        /// Up to two lines under the name in Tiles.
        public let tiles: [PropertyKey]
        /// Content layout: lines under the name (left) and labelled lines on the right.
        public let contentLeft: [PropertyKey]
        /// Content layout: labelled lines on the right.
        public let contentRight: [PropertyKey]

        /// Every property of the details pane in section order.
        public var detailsPaneKeys: [PropertyKey] { detailsPane.flatMap(\.keys) }
    }

    /// The family of an item (C.2.4). `location` supplies the context that the item alone does
    /// not carry (Trash items, network hosts).
    static func itemFamily(for item: FileItem, in location: Location? = nil) -> ItemFamily {
        if item.kind == .volume { return .volume }
        if item.kind == .virtual, let location, case .network = location { return .networkHost }
        if item.kind == .virtual, let location, case .networkHost = location { return .networkHost }
        if let location, case .trash = location { return .trashItem }
        if item.kind == .archiveEntry { return .archiveEntry }
        if item.kind.isContainer { return .folder }
        let type = item.contentType ?? UTType(filenameExtension: item.fileExtension)
        if let type, type.conforms(to: .application) || type.conforms(to: .applicationBundle) { return .application }
        if item.kind == .symlink || item.kind == .alias { return .link }
        let ext = item.fileExtension.lowercased()
        if ["url", "webloc", "inetloc"].contains(ext) || type.map({ conforms($0, "com.apple.web-internet-location") }) == true {
            return .internetShortcut
        }
        guard let type else { return .otherFile }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        if type.conforms(to: .pdf) { return .pdf }
        if isOfficeDocument(type) { return .officeDocument }
        if ["eml", "emlx"].contains(ext) || conforms(type, "com.apple.mail.emlx") || conforms(type, "com.apple.mail.email") {
            return .mail
        }
        if type.conforms(to: .text) { return .text }
        return .otherFile
    }

    /// The property lists of a family (C.2.4).
    static func properties(for family: ItemFamily) -> FamilyProperties {
        let anyGeneral: [PropertyKey] = [.type, .size, .folderPath, .dateModified, .dateCreated, .tags, .comments]
        let anySharing: [PropertyKey] = [.availabilityStatus, .sharingStatus, .sharedBy]
        let anyOrigin: [PropertyKey] = [.whereFrom]
        func anyFile(
            general extraGeneral: [PropertyKey] = [], content: [PropertyKey] = [], camera: [PropertyKey] = [],
            media: [PropertyKey] = [], origin extraOrigin: [PropertyKey] = []
        ) -> [DetailsPaneGroup] {
            var groups: [DetailsPaneGroup] = [DetailsPaneGroup(.header, [.name, .type, .size])]
            groups.append(DetailsPaneGroup(.general, anyGeneral + extraGeneral))
            if !content.isEmpty { groups.append(DetailsPaneGroup(.content, content)) }
            if !camera.isEmpty { groups.append(DetailsPaneGroup(.camera, camera)) }
            if !media.isEmpty { groups.append(DetailsPaneGroup(.media, media)) }
            groups.append(DetailsPaneGroup(.sharing, anySharing))
            groups.append(DetailsPaneGroup(.origin, extraOrigin + anyOrigin))
            return groups
        }
        switch family {
        case .otherFile:
            return FamilyProperties(detailsPane: anyFile(), infoTip: [.type, .size, .dateModified], tiles: [.type, .size],
                                    contentLeft: [.type], contentRight: [.dateModified, .size])
        case .folder:
            return FamilyProperties(
                detailsPane: [
                    DetailsPaneGroup(.header, [.name, .type]),
                    DetailsPaneGroup(.general, [.type, .folderPath, .dateModified, .dateCreated, .size, .itemCount, .tags, .comments]),
                    DetailsPaneGroup(.git, [.gitBranch]),
                ],
                infoTip: [.dateCreated, .size], tiles: [.type, .itemCount], contentLeft: [.type], contentRight: [.dateModified]
            )
        case .application:
            return FamilyProperties(
                detailsPane: [
                    DetailsPaneGroup(.header, [.name, .type, .size]),
                    DetailsPaneGroup(.general, [.type, .version, .architecture, .size, .copyright, .dateLastOpened]),
                ],
                infoTip: [.type, .version, .size], tiles: [.type, .version], contentLeft: [.type, .version],
                contentRight: [.dateModified, .size]
            )
        case .link:
            return FamilyProperties(
                detailsPane: [
                    DetailsPaneGroup(.header, [.name, .type]),
                    DetailsPaneGroup(.general, [.type, .linkTarget, .linkStatus, .dateModified]),
                ],
                infoTip: [.type, .linkTarget], tiles: [.type, .linkTarget], contentLeft: [.type], contentRight: [.linkTarget]
            )
        case .internetShortcut:
            return FamilyProperties(
                detailsPane: [
                    DetailsPaneGroup(.header, [.name, .type]),
                    DetailsPaneGroup(.general, [.type, .url, .dateModified]),
                ],
                infoTip: [.url], tiles: [.type, .url], contentLeft: [.url], contentRight: [.dateModified]
            )
        case .image:
            return FamilyProperties(
                detailsPane: anyFile(
                    general: [.rating], content: [.dimensions, .title],
                    camera: [.dateTaken, .cameraMaker, .cameraModel, .fStop, .exposureTime, .isoSpeed, .focalLength,
                             .lensModel, .latitude, .longitude],
                    origin: [.authors]
                ),
                infoTip: [.type, .dimensions, .size], tiles: [.dimensions, .size], contentLeft: [.type, .dimensions],
                contentRight: [.dateTaken, .size]
            )
        case .video:
            return FamilyProperties(
                detailsPane: anyFile(media: [.duration, .dimensions, .frameRate, .totalBitrate, .mediaCreated]),
                infoTip: [.duration, .dimensions, .size], tiles: [.duration, .dimensions], contentLeft: [.type],
                contentRight: [.duration, .size]
            )
        case .audio:
            return FamilyProperties(
                detailsPane: anyFile(
                    general: [.rating],
                    media: [.title, .artist, .album, .albumArtist, .year, .genre, .track, .duration, .bitRate]
                ),
                infoTip: [.artist, .album, .duration], tiles: [.artist, .album], contentLeft: [.artist, .album],
                contentRight: [.duration, .size]
            )
        case .pdf:
            return FamilyProperties(
                detailsPane: anyFile(content: [.title, .subject, .pages], origin: [.authors, .programName, .contentCreated]),
                infoTip: [.type, .authors, .size, .dateModified], tiles: [.type, .size], contentLeft: [.type, .authors],
                contentRight: [.dateModified, .size]
            )
        case .officeDocument:
            return FamilyProperties(
                detailsPane: anyFile(
                    content: [.title, .pages, .slideCount, .wordCount],
                    origin: [.authors, .lastSavedBy, .dateLastSaved, .programName]
                ),
                infoTip: [.type, .authors, .size, .dateModified], tiles: [.type, .size], contentLeft: [.type, .authors],
                contentRight: [.dateModified, .size]
            )
        case .mail:
            return FamilyProperties(
                detailsPane: anyFile(content: [.subject, .from, .to, .dateSent, .hasAttachments]),
                infoTip: [.from, .subject, .dateSent], tiles: [.from, .subject], contentLeft: [.from, .subject],
                contentRight: [.dateSent, .size]
            )
        case .text:
            return FamilyProperties(
                detailsPane: anyFile(content: [.encoding]), infoTip: [.type, .size, .dateModified], tiles: [.type, .size],
                contentLeft: [.type], contentRight: [.dateModified, .size]
            )
        case .archiveEntry:
            return FamilyProperties(
                detailsPane: [
                    DetailsPaneGroup(.header, [.name, .type, .size]),
                    DetailsPaneGroup(.general, [.type, .size, .compressedSize, .compressionRatio, .passwordProtected,
                                                .compressionMethod, .dateModified]),
                ],
                infoTip: [.type, .size, .compressedSize], tiles: [.type, .size], contentLeft: [.type],
                contentRight: [.dateModified, .size]
            )
        case .trashItem:
            return FamilyProperties(
                detailsPane: [
                    DetailsPaneGroup(.header, [.name, .type, .size]),
                    DetailsPaneGroup(.trash, [.originalLocation, .dateDeleted, .size, .type]),
                ],
                infoTip: [.originalLocation, .dateDeleted, .size], tiles: [.originalLocation, .dateDeleted],
                contentLeft: [.type, .originalLocation], contentRight: [.dateDeleted, .size]
            )
        case .volume:
            return FamilyProperties(
                detailsPane: [
                    DetailsPaneGroup(.header, [.name, .type]),
                    DetailsPaneGroup(.volume, [.type, .fileSystem, .totalSize, .freeSpace, .encryptionStatus, .protocol, .mountPoint]),
                ],
                infoTip: [.freeSpace, .totalSize], tiles: [.freeSpace, .totalSize], contentLeft: [.type, .fileSystem],
                contentRight: [.freeSpace, .totalSize]
            )
        case .networkHost:
            return FamilyProperties(
                detailsPane: [
                    DetailsPaneGroup(.header, [.name, .networkCategory]),
                    DetailsPaneGroup(.network, [.networkCategory, .services, .ipAddress, .model, .networkLocation]),
                ],
                infoTip: [.networkCategory, .networkLocation], tiles: [.networkCategory, .model],
                contentLeft: [.networkCategory], contentRight: [.networkLocation]
            )
        }
    }

    private static func conforms(_ type: UTType, _ identifier: String) -> Bool {
        guard let other = UTType(identifier) else { return type.identifier == identifier }
        return type.conforms(to: other)
    }

    /// OOXML, legacy Office, iWork, RTF and OpenDocument documents (C.2.4 "Office document").
    private static func isOfficeDocument(_ type: UTType) -> Bool {
        let identifier = type.identifier
        if identifier.hasPrefix("org.openxmlformats.") || identifier.hasPrefix("com.apple.iwork.")
            || identifier.hasPrefix("org.oasis-open.opendocument.") || identifier.hasPrefix("com.microsoft.word.")
            || identifier.hasPrefix("com.microsoft.excel.") || identifier.hasPrefix("com.microsoft.powerpoint.") {
            return true
        }
        return type.conforms(to: .rtf) || type.conforms(to: .rtfd) || type.conforms(to: .presentation)
            || type.conforms(to: .spreadsheet)
    }
}
