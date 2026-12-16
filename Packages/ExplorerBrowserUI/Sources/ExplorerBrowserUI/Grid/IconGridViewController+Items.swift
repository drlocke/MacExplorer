import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation

// MARK: - Data source and delegate

extension IconGridViewController: NSCollectionViewDataSource, NSCollectionViewDelegate {
    func numberOfSections(in collectionView: NSCollectionView) -> Int {
        sections.count
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        displayedCount(ofSection: section)
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: presentation.style.reuseIdentifier, for: indexPath) as? GridItem ?? GridItem()
        configure(item.itemView, at: GridPosition(section: indexPath.section, item: indexPath.item))
        return item
    }

    func collectionView(_ collectionView: NSCollectionView, viewForSupplementaryElementOfKind kind: NSCollectionView.SupplementaryElementKind,
                        at indexPath: IndexPath) -> NSView {
        let view = collectionView.makeSupplementaryView(ofKind: kind, withIdentifier: Self.headerIdentifier, for: indexPath) as? GridHeaderView
            ?? GridHeaderView(frame: .zero)
        configureHeader(view, section: indexPath.section)
        return view
    }

    func collectionView(_ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem, forRepresentedObjectAt indexPath: IndexPath) {
        // Scrolled away: the icon and thumbnail loads of the view are cancelled (VIEW-157).
        guard let gridItem = item as? GridItem, gridItem.itemView.renameField == nil else { return }
        gridItem.itemView.iconView.clear()
    }

    // MARK: Headers

    func configureHeader(_ view: GridHeaderView, section: Int) {
        guard let context, sections.indices.contains(section), let group = sections[section].group else { return }
        let palette = Theme.Palette(increasesTextContrast: context.environment.accessibility.increasesTextContrast,
                                    increasesContrast: context.environment.accessibility.increasesContrast)
        let header = view.header
        header.onToggle = { [weak self] groupID, all in self?.context?.selection.toggleGroup(groupID, allGroups: all) }
        header.onSelectAll = { [weak self] groupID in self?.context?.selection.selectGroup(groupID) }
        header.hasKeyboardFocus = focusedGroupID == group.id
        header.configure(group: group, isCollapsed: sections[section].isCollapsed, typography: context.environment.typography,
                         secondaryColor: palette.secondaryText, reducesMotion: context.environment.accessibility.reducesMotion)
        header.setAccessibilityElement(false)
    }

    /// The group header's custom actions (A11Y-G006): Collapse Group / Expand Group, Collapse
    /// All Groups, Expand All Groups.
    func groupAccessibilityActions(_ groupID: String) -> [NSAccessibilityCustomAction] {
        guard let context else { return [] }
        let collapsed = context.tab.contents.collapsedGroups.contains(groupID)
        let toggleTitle = CommandCatalog.descriptor(for: .groupCollapse)?.title(for: collapsed ? .variant(.alternate) : .standard) ?? CommandCatalog.title(of: .groupCollapse)
        return [
            NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(toggleTitle)) { [weak self] in
                MainActor.assumeIsolated {
                    self?.context?.selection.toggleGroup(groupID, allGroups: false)
                    return true
                }
            },
            NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .groupCollapseAll))) { [weak self] in
                MainActor.assumeIsolated {
                    self?.context?.selection.setAllGroups(collapsed: true)
                    return true
                }
            },
            NSAccessibilityCustomAction(name: AccessibleControlLabel.removingEllipsis(CommandCatalog.title(of: .groupExpandAll))) { [weak self] in
                MainActor.assumeIsolated {
                    self?.context?.selection.setAllGroups(collapsed: false)
                    return true
                }
            },
        ]
    }

    // MARK: Items

    /// The style environment of the item views.
    var styleEnvironment: ItemStyle.Environment {
        guard let context else { return ItemStyle.Environment() }
        return ItemStyle.Environment(context.environment.accessibility, settings: context.settings)
    }

    /// The image provider of the item views: the environment's, with folder previews in the
    /// icon layouts (VIEW-155).
    var itemImageProvider: (any ItemImageProviding)? {
        guard let context else { return nil }
        guard let base = context.environment.imageProvider else { return context.imageProvider(over: nil) }
        guard presentation.style.isIconStyle || presentation.style == .tiles || presentation.style == .content,
              let previews = context.environment.folderPreviews else { return context.imageProvider(over: base) }
        let volume = context.tab.folderURL.flatMap { context.app.volumes.volume(containing: $0)?.info }
        // Virtual items (shares are folders) never reach the folder previews. Without folder
        // previews a folder's own picture still shows (PANE-139).
        return context.imageProvider(over: folderPreviewProvider(base: base, previews: previews, volume: volume,
                                                                 picturesOnly: !presentation.showsFolderPreviews))
    }

    /// The Git badge of an item in the icon, Tiles and Content layouts (DEV-125): the letter of
    /// its status (C, U, A, S, R, M) inside a repository whose Git status is shown; a folder
    /// shows its contents' highest-priority status (D-29); `nil` for clean items and in List.
    func gitBadge(for item: FileItem) -> GitBadgeStatus? {
        guard let context, presentation.style.isIconStyle || presentation.style == .tiles || presentation.style == .content,
              let status = context.tab.git.fileStatus(of: item.id) else { return nil }
        return GitBadgeStatus(rawValue: status.rawValue)
    }

    /// Whether an item is a disk of This Mac that is locked by its encryption and waits for its
    /// password (DEV-024): its tile shows the padlock and VoiceOver says "locked".
    func isLockedEncryptedDisk(_ item: FileItem) -> Bool {
        guard let context, case .disk(let bsdName)? = VirtualItems.target(of: item) else { return false }
        return context.app.volumes.unmountedDisks.first { $0.bsdName == bsdName }?.isLockedEncryptedVolume == true
    }

    /// Shows the item of a position in a view.
    func configure(_ view: GridItemView, at position: GridPosition) {
        guard let context, let item = item(at: position) else { return }
        let state = visualState(for: item)
        let volume = context.app.volumes.volume(containing: item.url)?.info
        let policy = context.app.volumePolicy.policy(for: context.tab.location)
        let usesIconCheckBox = presentation.showsCheckBoxes && !(presentation.style.isSingleLineRow || presentation.style == .content)
        var iconContent = ItemIconContent(
            item: item, iconSize: presentation.iconSize, isCut: state.isCut, showsHiddenItems: presentation.showsHiddenItems,
            isEncrypted: isLockedEncryptedDisk(item),
            requestsThumbnail: presentation.requestsThumbnails, volume: volume, allowsCustomIcon: policy.showsCustomIcons,
            marksBrokenLinks: context.setting(AppSettings.Keys.viewIconsBrokenAliasBadge),
            marksQuarantine: context.setting(AppSettings.Keys.viewIconsQuarantineBadge),
            showsFileIconOnThumbnails: context.setting(AppSettings.Keys.viewFileIconOnThumbnails),
            showsVideoDuration: context.setting(AppSettings.Keys.viewIconsVideoDurationBadge) && presentation.iconSize >= 80,
            showsCloudBadge: context.showsCloudBadge(for: item, isHovered: state.isHovered),
            gitStatus: gitBadge(for: item),
            checkbox: usesIconCheckBox ? (state.isSelected ? .on : .off) : nil
        )
        iconContent.progress = progressOverlay(for: item)
        iconContent.partialCopyLabel = context.partialCopyLabel(of: item)
        var configuration = GridItemConfiguration(item: item, displayName: context.nameFormatter.displayName(for: item), presentation: presentation,
                                                  iconContent: iconContent, state: state)
        configuration.showsFocusRing = showsFocusRing(on: item.id)
        configuration.showsFullName = showsFullName(at: position)
        configuration.checkBoxVisible = checkBoxVisible(for: item.id, isSelected: state.isSelected)
        configuration.styleEnvironment = styleEnvironment
        configuration.labelPlate = labelPlate
        configuration.highlighter = context.hitHighlighter
        if presentation.showsSnippetLine { configuration.snippet = snippet(for: item) }
        if presentation.style == .tiles || presentation.style == .content, item.kind == .volume,
           context.app.volumes.volume(mountedAt: item.url)?.capabilities.isEjectable == true {
            let name = context.nameFormatter.displayName(for: item)
            configuration.eject = (loc("grid.eject.accessibility \(name)"), { [weak context] in
                context?.sendPaneCommand(.driveEject, clickedItem: item, items: [item])
            })
        }
        configuration.separatorColor = Theme.Palette(increasesTextContrast: context.environment.accessibility.increasesTextContrast,
                                                     increasesContrast: context.environment.accessibility.increasesContrast).separator
        if let frame = frame(atPosition: position) { configuration.isNarrow = presentation.isNarrowContent(width: frame.width) }
        switch presentation.style {
        case .icons:
            if presentation.showsItemInfo { configuration.infoText = itemInfo(for: item) }
        case .tiles:
            let lines = tileLines(for: item)
            configuration.lines = lines.texts
            configuration.capacity = lines.capacity
        case .content:
            let lines = contentLines(for: item)
            configuration.lines = lines.left
            configuration.rightLines = lines.right
            configuration.capacity = lines.capacity
        case .smallIcons, .list:
            break
        }
        view.onCheckBoxToggle = { [weak self] id in self?.context?.tab.selection.toggleCheckBox(id) }
        view.iconView.onCancelProgress = { [weak context] in context?.cancelForeignProgress(of: item) }
        view.configure(configuration, imageProvider: itemImageProvider, accessibility: context.environment.accessibility)
    }

    /// The progress over an item's icon: another app's bar with its (x) in the icon, Tiles and
    /// Content layouts (List dims the name instead, MAC-G051), the ring of an item one of
    /// MacExplorer's transfers is still writing in every layout (OPS-G005).
    func progressOverlay(for item: FileItem) -> ItemProgressOverlay? {
        guard let progress = context?.progress(of: item) else { return nil }
        if progress.isForeign, presentation.style == .list { return nil }
        return progress.overlay
    }

    // MARK: Lines (VIEW-008, VIEW-009, VIEWS-G242)

    private func value(of key: PropertyKey, for item: FileItem) -> PropertyValue {
        guard let context else { return .none }
        return context.tab.directory?.extendedValue(of: item.id, key: key) ?? item.propertyValue(for: key, context: context.valueContext)
    }

    private func text(of key: PropertyKey, for item: FileItem) -> String {
        guard let context else { return "" }
        return context.valueFormatter.string(for: value(of: key, for: item), key: key, surface: .text, context: context.valueContext)
    }

    /// The capacity of a volume item: the mounted volume's, else the cached capacity an offline
    /// network location carries (`totalSize` and `freeSpace`, D-71).
    func volumeCapacity(of item: FileItem) -> VolumeCapacity? {
        if item.kind == .volume, let capacity = context?.app.volumes.volume(mountedAt: item.url)?.capacity { return capacity }
        guard case .size(let total)? = item.extra[.totalSize], case .size(let free)? = item.extra[.freeSpace], total > 0 else { return nil }
        return VolumeCapacity(total: total, available: free)
    }

    private func capacityModel(of item: FileItem) -> CapacityBarModel? {
        guard let context, let capacity = volumeCapacity(of: item), capacity.total > 0 else { return nil }
        return CapacityBarModel(freeBytes: capacity.free, totalBytes: capacity.total, sizeUnits: context.setting(AppSettings.Keys.viewSizeUnits),
                                locale: LocalizationOverride.formattingLocale)
    }

    /// Whether folders show their item count: Show item info, and not on network volumes
    /// unless "Count items in folders" is on (VIEWS-G242, VIEWS-G273).
    var countsFolderItems: Bool {
        guard let context, presentation.showsItemInfo else { return false }
        return context.app.volumePolicy.policy(for: context.tab.location).countsFolderItems
    }

    /// The item info line of the icon layouts (VIEWS-G242): folders their item count, images
    /// their dimensions, audio and video their length, volumes their free space.
    func itemInfo(for item: FileItem) -> String? {
        guard let context else { return nil }
        let family = PropertyCatalog.itemFamily(for: item, in: context.tab.location)
        switch family {
        case .folder:
            guard countsFolderItems else { return nil }
            switch value(of: .itemCount, for: item) {
            case .integer(let count): return loc("grid.itemInfo.items \(Int(count))")
            case .number(let count): return loc("grid.itemInfo.items \(Int(count))")
            default: return nil
            }
        case .image:
            let text = self.text(of: .dimensions, for: item)
            return text.isEmpty ? nil : text
        case .audio, .video:
            // The positional form in both date styles ("3:12", "1:02:03", §C.4.4).
            guard case .duration(let seconds) = value(of: .duration, for: item) else { return nil }
            return context.valueFormatter.positionalDurationString(seconds)
        case .volume:
            guard let capacity = volumeCapacity(of: item) else { return nil }
            let free = context.valueFormatter.string(for: .size(capacity.free), key: .size, surface: .text, context: context.valueContext)
            return loc("grid.itemInfo.free \(free)")
        default:
            return nil
        }
    }

    /// The Tiles lines (Appendix C §C.2.4, "Tiles lines"): up to two values, empty ones
    /// omitted; volumes show the capacity bar and "X GB free of Y GB".
    func tileLines(for item: FileItem) -> (texts: [String], capacity: CapacityBarModel?) {
        guard let context else { return ([], nil) }
        let family = PropertyCatalog.itemFamily(for: item, in: context.tab.location)
        if family == .volume || VirtualItems.isVirtual(item), let model = capacityModel(of: item) { return ([model.text], model) }
        var keys = PropertyCatalog.properties(for: family).tiles
        if family == .folder, !presentation.showsItemInfo { keys.removeAll { $0 == .itemCount } }
        if family == .folder, let index = keys.firstIndex(of: .itemCount) {
            keys.remove(at: index)
            var texts = keys.map { text(of: $0, for: item) }.filter { !$0.isEmpty }
            if let info = itemInfo(for: item) { texts.append(info) }
            return (Array(texts.prefix(2)), nil)
        }
        return (Array(keys.map { text(of: $0, for: item) }.filter { !$0.isEmpty }.prefix(2)), nil)
    }

    /// The Content lines (VIEW-009): up to two unlabelled lines under the name and up to two
    /// labelled values ("Date modified: …") in the right block.
    func contentLines(for item: FileItem) -> (left: [String], right: [String], capacity: CapacityBarModel?) {
        guard let context else { return ([], [], nil) }
        let family = PropertyCatalog.itemFamily(for: item, in: context.tab.location)
        let properties = PropertyCatalog.properties(for: family)
        let titleContext: PropertyTitleContext = context.isInTrash ? .trash : .column
        let left = Array(properties.contentLeft.map { text(of: $0, for: item) }.filter { !$0.isEmpty }.prefix(2))
        var right: [String] = []
        for key in properties.contentRight {
            let value: String
            switch key {
            case .freeSpace, .totalSize:
                guard let capacity = volumeCapacity(of: item) else { continue }
                value = context.valueFormatter.string(for: .size(key == .freeSpace ? capacity.free : capacity.total), key: .size, surface: .text,
                                                      context: context.valueContext)
            default:
                value = text(of: key, for: item)
            }
            guard !value.isEmpty else { continue }
            let title = PropertyCatalog.descriptor(for: key)?.title(in: titleContext) ?? key.rawValue
            right.append(loc("infoTip.line \(title) \(value)"))
            if right.count == 2 { break }
        }
        return (left, right, family == .volume ? capacityModel(of: item) : nil)
    }

    // MARK: Accessibility (A11Y-G005)

    /// The description of an item as every layout speaks it (A11Y-G002).
    func accessibilityDescriptor(for id: ItemID) -> AXItemDescriptor? {
        guard let context, let item = context.tab.contents.item(withID: id) else { return nil }
        let state = visualState(for: item)
        let iconContent = ItemIconContent(item: item, iconSize: presentation.iconSize, isCut: state.isCut, showsHiddenItems: presentation.showsHiddenItems,
                                          isEncrypted: isLockedEncryptedDisk(item), marksQuarantine: context.setting(AppSettings.Keys.viewIconsQuarantineBadge),
                                          gitStatus: gitBadge(for: item), progress: progressOverlay(for: item),
                                          partialCopyLabel: context.partialCopyLabel(of: item))
        let style = ItemStyle(state: state, environment: styleEnvironment, shape: presentation.style.shape)
        let plan = ItemBadgePlanner.plan(for: iconContent, showsThumbnail: false, style: style, iconRect: CGRect(x: 0, y: 0, width: presentation.iconSize, height: presentation.iconSize))
        // "Report.pdf, downloading, 45 percent" (MAC-G051): the progress comes right after the name.
        let progress = context.progress(of: item).map { [$0.spokenState] } ?? []
        // A disk locked by its encryption says "locked" like a locked file (DEV-024).
        let locked = isLockedEncryptedDisk(item) ? [IconBadge.locked.accessibilityDescription] : []
        let badges = progress + locked + plan.additionalAccessibilityStates + style.accessibilityStates
        let verbosity = ItemSpeechFormatter.Verbosity(rawValue: context.setting(AppSettings.Keys.accessibilityItemDescriptions).rawValue) ?? .standard
        return AXItemDescriptor(item: item, speech: context.speechContext(for: item), verbosity: verbosity, surface: .standalone,
                                returnKeyRenames: context.setting(AppSettings.Keys.keyboardReturnKeyRenames), badgeStates: badges)
    }

    /// The item commands as custom actions (A11Y-G008), built when VoiceOver asks.
    func accessibilityActions(for id: ItemID) -> (actions: [NSAccessibilityCustomAction], source: AnyObject)? {
        guard let context, let item = context.tab.contents.item(withID: id) else { return nil }
        let source = DispatcherCommandSource(app: context.app, context: context.app.dispatcher.contextMenuContext(
            tab: context.tab, targetKind: context.menus.targetKind(for: [item]), clickedItem: item))
        let actionContext = AXItemActions.Context(
            isFolder: item.isFolderLike, targetCount: context.tab.selection.isSelected(item.id) ? context.tab.selection.count : 1,
            clipboardHasFiles: context.app.clipboard.canPaste, showsEnclosingFolder: context.tab.search.isActive,
            offersPinning: item.isFolderLike
        )
        return (AXItemActions.makeCustomActions(for: actionContext, commands: source), source)
    }

    /// AXPress: opens the item (VIEW-195).
    func accessibilityOpen(_ id: ItemID) -> Bool {
        guard let context, context.tab.contents.item(withID: id) != nil else { return false }
        context.selection.open(id, modifiers: [])
        return true
    }

    /// AXShowMenu: the item's context menu at its frame (VIEW-192).
    func accessibilityShowMenu(for id: ItemID) -> Bool {
        guard let context, context.tab.contents.item(withID: id) != nil else { return false }
        if !context.tab.selection.isSelected(id) { context.tab.selection.select(id) }
        context.tab.selection.moveFocus(to: id, selects: false)
        context.menus.presentForFocusedItem(modifiers: [])
        return true
    }
}
