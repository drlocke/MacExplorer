import Foundation

extension SettingValue: SettingValueConvertible {
    public init?(settingValue: SettingValue) { self = settingValue }
    public var settingValue: SettingValue { self }
}

extension AppSettings {
    /// `view.textSizePerLayout` default: 12 pt for icon layouts, 13 pt for all others (VIEWS-G241).
    public static let defaultTextSizePerLayout: [String: Int] = Dictionary(
        uniqueKeysWithValues: LayoutFamily.allCases.map { ($0.rawValue, $0.defaultTextSize) }
    )

    /// `view.details.fillWeights` default: Name, usually the longest text, takes all the empty
    /// space (VIEW-025).
    public static let defaultDetailsFillWeights: [String: Int] = [PropertyKey.name.rawValue: 1]

    /// The accepted weights of `view.details.fillWeights`.
    public static let detailsFillWeightRange: ClosedRange<Int> = 1...10

    /// `navigation.gallery.collection` default: Pictures, Desktop, Downloads (§5.5, PANE-058).
    /// Stored as home-relative paths; the store bookmarks them once the folders are resolved.
    public static let defaultGalleryCollection: [StoredBookmark] = [
        .path("~/Pictures"), .path("~/Desktop"), .path("~/Downloads"),
    ]

    /// `integrations.editors` default: plain text → TextEdit, images → Preview, movies → QuickTime
    /// Player (CMD-207).
    public static let defaultEditors: [String: String] = [
        "public.plain-text": "com.apple.TextEdit",
        "public.image": "com.apple.Preview",
        "public.movie": "com.apple.QuickTimePlayerX",
    ]

    /// `advanced.driveLetters` default: C: is the startup volume (NAV-053).
    public static let defaultDriveLetters: [String: String] = ["C": startupVolumeToken]

    /// `ui.commandBar.items` default: the Windows 11 layout of Appendix A §6.1 (New, Cut, Copy,
    /// Paste, Rename, Share, Delete, Sort, View, Filter, See more, Details at the trailing edge).
    public static let defaultCommandBarItems: [CommandID] = [
        .fileNewMenu, .editCut, .editCopy, .editPaste, .fileRename, .shareShare, .fileMoveToTrash,
        .sortMenu, .viewLayoutMenu, .viewFilterMenu, .viewSeeMore, .viewTwoFolders, .viewDetailsPane,
    ]

    /// `ui.home.expandedSections` default: every section expanded (PANE-040).
    public static let defaultExpandedHomeSections: [String: Bool] = Dictionary(
        uniqueKeysWithValues: HomeSectionID.allCases.map { ($0.rawValue, true) }
    )

    /// `ui.navigationPane.expandedSections` default: everything but workspaces and servers (PANE-169).
    public static let defaultExpandedNavigationSections: [String: Bool] = Dictionary(
        uniqueKeysWithValues: NavigationPaneSection.allCases.map { ($0.rawValue, $0.isExpandedByDefault) }
    )
}

// MARK: - Convenience accessors for structured values

extension AppSettings.View {
    /// The text size of a layout family in points (10–16, VIEWS-G241).
    public func textSize(for family: AppSettings.LayoutFamily) -> Int {
        textSizePerLayout[family.rawValue] ?? family.defaultTextSize
    }

    /// Sets the text size of one layout family (clamped to 10–16 pt).
    public mutating func setTextSize(_ size: Int, for family: AppSettings.LayoutFamily) {
        var sizes = textSizePerLayout
        sizes[family.rawValue] = min(max(size, 10), 16)
        textSizePerLayout = sizes
    }
}

extension AppSettings.UIState {
    /// Whether a Home section is expanded (default: expanded).
    public func isHomeSectionExpanded(_ section: AppSettings.HomeSectionID) -> Bool {
        homeExpandedSections[section.rawValue] ?? true
    }

    /// Expands or collapses a Home section.
    public mutating func setHomeSection(_ section: AppSettings.HomeSectionID, expanded: Bool) {
        var sections = homeExpandedSections
        sections[section.rawValue] = expanded
        homeExpandedSections = sections
    }
}

extension AppSettings.Files {
    /// Whether deleting on a volume removes items immediately (the per-volume override of
    /// `files.trash.removeImmediately`), or `nil` when the volume has no override.
    public func removesImmediately(onVolume volumeUUID: String) -> Bool? {
        trashRemoveImmediately[volumeUUID]
    }

    /// Sets or clears (`nil`) the per-volume override.
    public mutating func setRemovesImmediately(_ value: Bool?, onVolume volumeUUID: String) {
        var overrides = trashRemoveImmediately
        overrides[volumeUUID] = value
        trashRemoveImmediately = overrides
    }

    /// When uploaded files of a cloud are freed (DEV-210). `cloudID` is the folder name of the
    /// cloud ("OneDrive-Personal"), "iCloudDrive" for iCloud Drive.
    public func cloudFreePolicy(for cloudID: String) -> AppSettings.CloudFreePolicy {
        cloudFreeAfterUpload[cloudID] ?? .standard
    }

    /// Sets when uploaded files of a cloud are freed. The choice is stored even when it is the
    /// default, so a later default never changes what the user chose.
    public mutating func setCloudFreePolicy(_ policy: AppSettings.CloudFreePolicy, for cloudID: String) {
        cloudFreeAfterUpload[cloudID] = policy
    }
}

extension AppSettings.Keyboard {
    /// The user's binding overrides as chords per command (empty list = unbound, Appendix A §1.1).
    public var overridesByCommand: [CommandID: [String]] {
        Dictionary(uniqueKeysWithValues: bindingOverrides.map { (CommandID(rawValue: $0.key), $0.value) })
    }

    /// Sets the chords of one command, or removes its override (`nil`).
    public mutating func setOverride(_ chords: [String]?, for command: CommandID) {
        var overrides = bindingOverrides
        overrides[command.rawValue] = chords
        bindingOverrides = overrides
    }
}

extension AppSettings.Advanced {
    /// The volume UUID assigned to a drive letter (`startup` = the startup volume), NAV-053.
    public func volume(forDriveLetter letter: String) -> String? {
        driveLetters[letter.uppercased()]
    }
}
