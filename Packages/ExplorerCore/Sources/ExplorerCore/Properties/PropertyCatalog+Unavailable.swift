// Generated from docs/plan/appendix-c-properties.md §C.1.24. English documentation data for
// docs/FEATURES.md and tests; these properties never appear in Choose Details.

public extension PropertyCatalog {
    /// A family of Windows *Choose Details* properties that MacExplorer does not offer (C.1.24).
    struct UnavailableWindowsProperties: Hashable, Sendable {
        /// The family name, followed by the Windows property names, as listed in Appendix C.
        public let windowsProperties: String
        /// Why macOS has no equivalent.
        public let reason: String
        /// The Mac alternative as described in Appendix C ("—" when there is none).
        public let macAlternative: String
        /// The catalog properties named as alternatives.
        public let alternativeKeys: [PropertyKey]
    }

    /// The Windows properties that are not available on macOS (C.1.24).
    static let unavailableWindowsProperties: [UnavailableWindowsProperties] = [
        UnavailableWindowsProperties(
            windowsProperties: "Contact fields: Anniversary, Assistant's name, Assistant's phone, Birthday, Business address/city/country or region/home page/P.O. box/phone/postal code/state or province/street, Callback number, Car phone, Children, Company main phone, Department, E-mail address, E-mail2, E-mail3, E-mail display name, E-mail list, Fax, First name, Full name, Gender, Hobbies, Home address/city/country or region/fax/phone/P.O. box/postal code/state or province/street, IM addresses, Initials, Job title, Last name, Manager's name, Middle name, Mobile phone, Nickname, Office location, Pager, Personal title, Primary e-mail, Primary phone, Profession, Spouse/Partner, Suffix, TTY/TDD phone, Telex, Web page",
            reason: "Windows Contacts (.contact) store; macOS contacts live in the Contacts database, not in files",
            macAlternative: ".vcf files: whatever Spotlight exposes (kMDItemEmailAddresses, kMDItemPhoneNumbers) appears under PD Spot",
            alternativeKeys: []
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Message state: BCC, BCC addresses, Attachments (names), Flag color, Flag status, Follow-up flag, Importance/Priority, Is read, Is flagged, Is deleted, Is online, Sensitivity, Conversation ID",
            reason: "Outlook/PIM state; Mail keeps it in its private database, not in .eml/.emlx",
            macAlternative: "from, to, cc, dateSent, dateReceived, hasAttachments (C.1.15)",
            alternativeKeys: [.from, .to, .cc, .dateSent, .dateReceived, .hasAttachments]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Calendar, meeting, task and journal items: Start, End, Duration (meeting), Location (meeting), Organizer, Attendees, Resources, Is recurring, Reminder time, Date completed, Due date, Task owner, Task status, Percent complete, Project, Billing information, Mileage, Journal entry type",
            reason: "Outlook items, no file equivalent (SRCH-053, SRCH-062)",
            macAlternative: "—",
            alternativeKeys: []
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Recorded TV: Broadcast date, Channel number, Closed captioning, Episode name, Episode number, Is DTV content, Is HDTV content, Network affiliation, Original broadcast date, Program description, Recording time, Rerun, Station call sign, Station name",
            reason: ".wtv/.dvr-ms formats have no macOS parser (SRCH-051)",
            macAlternative: "Generic video properties",
            alternativeKeys: []
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Games: Game rating, Game rating descriptors, Developer, Game ID",
            reason: "Windows Games Explorer data",
            macAlternative: "—",
            alternativeKeys: []
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Offline Files and Sync Center: Offline availability, Offline status, Sync partnership, Transfer order",
            reason: "Windows Offline Files (CSC) has no macOS equivalent (DEV-058)",
            macAlternative: "cloudStatus, availabilityStatus for cloud folders",
            alternativeKeys: [.cloudStatus, .availabilityStatus]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Per-file encryption (EFS \"Encryption status\" on files), NTFS compression as its own column",
            reason: "macOS has volume-level encryption only; decmpfs compression is a flag (DEV-166, DEV-167)",
            macAlternative: "encryptionStatus (volumes), attributes letter C",
            alternativeKeys: [.encryptionStatus, .attributes]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "File ownership (Windows Information Protection), Sensitivity labels (Microsoft Purview)",
            reason: "No macOS concept",
            macAlternative: "—",
            alternativeKeys: []
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Shared with (list of people)",
            reason: "No public API for the participant list of an iCloud share",
            macAlternative: "sharingStatus, sharedBy, lastEditedBy",
            alternativeKeys: [.sharingStatus, .sharedBy, .lastEditedBy]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Shortcut (.lnk) fields: Link arguments, Start in, Shortcut key, Run, Comment (shortcut)",
            reason: "Windows .lnk properties; aliases have none (DEV-181)",
            macAlternative: "linkTarget, linkStatus",
            alternativeKeys: [.linkTarget, .linkStatus]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Date visited (internet shortcuts)",
            reason: "Not stored on macOS",
            macAlternative: "url",
            alternativeKeys: [.url]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Microsoft 365 / Graph: Activity (Home), Recommended reason, Related people and files",
            reason: "Microsoft Graph (PANE-049, PANE-072, PANE-073)",
            macAlternative: "sharedBy, lastEditedBy, dateLastOpened",
            alternativeKeys: [.sharedBy, .lastEditedBy, .dateLastOpened]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Photo: Flash maker, Flash model",
            reason: "No standard EXIF tag (maker notes only)",
            macAlternative: "—",
            alternativeKeys: []
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Photo: People names, Event, Date acquired, Date imported",
            reason: "Written by Windows Photo Gallery / import wizard (XMP MP regions, Windows-only fields); not read in v1",
            macAlternative: "keywords, tags",
            alternativeKeys: [.keywords, .tags]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Office legacy binary formats (.doc/.xls/.ppt) OLE summary properties: Word count, Character count, Line count, Paragraph count, Template, Last printed, Total editing time, Revision number",
            reason: "OLE property sets are not parsed in v1; Spotlight exposes only title, authors and pages for them",
            macAlternative: "OOXML equivalents (C.1.6, C.1.7)",
            alternativeKeys: []
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Document status and SharePoint fields: Status (document), Priority, Document ID, Client ID, Division",
            reason: "SharePoint/Outlook columns, not stored in files macOS reads",
            macAlternative: "contentStatus (OOXML)",
            alternativeKeys: [.contentStatus]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Windows executables (PE version resource): Original filename, Internal name, Legal trademarks, Private build, Special build, Language (executable), Company (executable)",
            reason: "Windows PE resources are not parsed",
            macAlternative: "fileVersion, productVersion, productName, copyright for Mac bundles",
            alternativeKeys: [.fileVersion, .productVersion, .productName, .copyright]
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Windows Media library data: Period, Album ID, Content distributor, Provider rating, Provider style, Share user rating, Writers, Promotion URL, User web URL",
            reason: "Stored in the Windows Media Player library or without a standard tag",
            macAlternative: "ID3/iTunes-backed music properties (C.1.12)",
            alternativeKeys: []
        ),
        UnavailableWindowsProperties(
            windowsProperties: "Drive letters, \"Space used\" as a separate column",
            reason: "No drive letters on macOS (PANE-007)",
            macAlternative: "name, totalSize, freeSpace, percentFull",
            alternativeKeys: [.name, .totalSize, .freeSpace, .percentFull]
        ),
    ]
}
