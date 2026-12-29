import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerPreview
import ExplorerStores
import SwiftUI

// MARK: - Navigation: tags (MAC-G022, MAC-G023)

/// The tag registry editor: one row per tag with its colour, editable name, "Show in navigation
/// pane" and item count, the New Tag button and the seven Favorite Tags slots that accept drags.
struct TagRegistryRow: View {
    let tags: TagSettingsModel
    @State private var newTagName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FavoriteTagsStrip(tags: tags)
            if tags.entries.isEmpty {
                Text(loc("settings.tags.empty")).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 0) {
                    ForEach(tags.entries) { entry in
                        TagEntryRow(tags: tags, entry: entry)
                        if entry.id != tags.entries.last?.id { Divider() }
                    }
                }
            }
            HStack {
                TextField(loc("settings.tags.newName"), text: $newTagName)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 220)
                    .onSubmit(addTag)
                    .accessibilityLabel(loc("settings.tags.newName"))
                Button(loc("settings.tags.add"), action: addTag)
                    .disabled(newTagName.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("settings.tags.add")
                Spacer()
            }
            if let problem = tags.lastProblem {
                SettingsNote(text: problem, symbolName: "exclamationmark.triangle.fill", isError: true)
            }
            if !tags.canEditItems {
                SettingsNote(text: loc("settings.tags.commandsUnavailable"))
            }
        }
        .task { await tags.loadCounts() }
    }

    private func addTag() {
        if tags.addTag(named: newTagName) != nil { newTagName = "" }
    }
}

/// The Favorite Tags strip: seven slots; drop a tag on a slot to put it there, drag it out to
/// remove it (MAC-G022; the strip drives the context-menu tag row, D-19).
struct FavoriteTagsStrip: View {
    let tags: TagSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(loc("settings.tags.favorites")).font(.subheadline.weight(.semibold))
            HStack(spacing: 6) {
                ForEach(tags.favoriteSlots, id: \.slot) { slot in
                    FavoriteSlotView(tags: tags, slot: slot.slot, entry: slot.entry)
                }
            }
            .dropDestination(for: String.self) { names, location in
                // A drop between slots goes to the first free slot.
                guard let name = names.first, let free = tags.favoriteSlots.first(where: { $0.entry == nil })?.slot else { return false }
                tags.placeFavorite(name, inSlot: free)
                return true
            }
            Text(loc("settings.tags.favoritesHelp")).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

/// One slot of the Favorite Tags strip.
struct FavoriteSlotView: View {
    let tags: TagSettingsModel
    let slot: Int
    let entry: TagRegistryEntry?
    @State private var isTargeted = false

    var body: some View {
        Group {
            if let entry {
                TagChip(entry: entry)
                    .draggable(entry.name)
                    .contextMenu {
                        Button(loc("settings.tags.removeFromFavorites")) { tags.removeFavorite(entry.name) }
                    }
                    .accessibilityLabel(entry.name)
                    .accessibilityAction(named: loc("settings.tags.removeFromFavorites")) { tags.removeFavorite(entry.name) }
            } else {
                Text(verbatim: "\(slot)")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: 64, height: 22)
                    .background(RoundedRectangle(cornerRadius: 11).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3])).foregroundStyle(.tertiary))
                    .accessibilityLabel(loc("settings.tags.emptySlot \(slot)"))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.accentColor, lineWidth: isTargeted ? 2 : 0))
        .dropDestination(for: String.self) { names, _ in
            guard let name = names.first else { return false }
            tags.placeFavorite(name, inSlot: slot)
            return true
        } isTargeted: { isTargeted = $0 }
    }
}

/// A tag as a capsule with its colour dot.
struct TagChip: View {
    let entry: TagRegistryEntry

    var body: some View {
        HStack(spacing: 4) {
            TagColorDot(color: entry.color)
            Text(entry.name).lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(minWidth: 64, minHeight: 22)
        .background(Capsule().fill(Color(nsColor: .quaternaryLabelColor)))
    }
}

/// A tag colour dot (a ring for "None").
struct TagColorDot: View {
    let color: TagColor

    /// The colour's name ("Red" / „Rot“).
    static func title(of color: TagColor) -> String {
        switch color {
        case .none: loc("settings.tagColor.0")
        case .gray: loc("settings.tagColor.1")
        case .green: loc("settings.tagColor.2")
        case .purple: loc("settings.tagColor.3")
        case .blue: loc("settings.tagColor.4")
        case .yellow: loc("settings.tagColor.5")
        case .red: loc("settings.tagColor.6")
        case .orange: loc("settings.tagColor.7")
        }
    }

    var body: some View {
        if let system = color.systemColor {
            Circle().fill(Color(nsColor: system)).frame(width: 10, height: 10).accessibilityHidden(true)
        } else {
            Circle().strokeBorder(Color.secondary, lineWidth: 1).frame(width: 10, height: 10).accessibilityHidden(true)
        }
    }
}

/// One tag of the registry.
struct TagEntryRow: View {
    let tags: TagSettingsModel
    let entry: TagRegistryEntry
    @State private var name = ""

    var body: some View {
        HStack(spacing: 10) {
            Picker(loc("settings.tags.color"), selection: Binding(
                get: { entry.color },
                set: { color in Task { await tags.setColor(color, for: entry) } }
            )) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    Label { Text(TagColorDot.title(of: color)) } icon: { TagColorDot(color: color) }.tag(color)
                }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(!tags.canEditItems)
            .accessibilityLabel(loc("settings.tags.color"))
            TextField(loc("settings.tags.name"), text: $name)
                .textFieldStyle(.plain)
                .onSubmit { Task { await tags.rename(entry, to: name) } }
                .disabled(!tags.canEditItems)
                .accessibilityLabel(loc("settings.tags.name"))
            Text(tags.countText(of: entry))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Toggle(loc("settings.tags.showInSidebar"), isOn: Binding(
                get: { entry.showInSidebar },
                set: { tags.setShowInSidebar($0, for: entry) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .help(loc("settings.tags.showInSidebar"))
            .accessibilityLabel(loc("settings.tags.showInSidebar"))
            Menu {
                if entry.favoriteSlot == nil {
                    Button(loc("settings.tags.addToFavorites")) {
                        if let free = tags.favoriteSlots.first(where: { $0.entry == nil })?.slot { tags.placeFavorite(entry.name, inSlot: free) }
                    }
                } else {
                    Button(loc("settings.tags.removeFromFavorites")) { tags.removeFavorite(entry.name) }
                }
                Divider()
                Button(loc("settings.tags.delete"), role: .destructive) { Task { await tags.delete(entry) } }
                    .disabled(!tags.canEditItems)
            } label: {
                Image(systemName: "ellipsis.circle").accessibilityLabel(entry.name)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 4)
        .draggable(entry.name)
        .onAppear { name = entry.name }
        .onChange(of: entry.name) { _, newValue in name = newValue }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(entry.name)
    }
}

// MARK: - Navigation: Home, Gallery, Finder sidebar

/// The Home sections with their order and visibility (PANE-040).
struct HomeSectionsRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.navigationHomeSections.name
        let sections = model.homeSections
        VStack(alignment: .leading, spacing: 4) {
            Text(SettingsStrings.plainLabel(for: key))
            ForEach(Array(sections.enumerated()), id: \.element.id) { index, section in
                HStack {
                    Toggle(SettingsModel.homeSectionTitle(section.id), isOn: Binding(
                        get: { section.visible },
                        set: { model.setHomeSection(section.id, visible: $0) }
                    ))
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("setting.\(key).\(section.id.rawValue)")
                    Spacer()
                    SectionMoveButtons(index: index, count: sections.count) { model.moveHomeSection(section.id, by: $0) }
                }
            }
            SettingsRowNotes(model: model, row: row)
        }
    }
}

/// The sections of the navigation pane in their order (PANE-169).
struct NavigationSectionsRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.navigationPaneSectionOrder.name
        let sections = model.navigationSections
        VStack(alignment: .leading, spacing: 4) {
            Text(SettingsStrings.plainLabel(for: key))
            ForEach(Array(sections.enumerated()), id: \.element) { index, section in
                HStack {
                    Text(section.title)
                    Spacer()
                    SectionMoveButtons(index: index, count: sections.count) { model.moveNavigationSection(section, by: $0) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(section.title)
                .accessibilityIdentifier("setting.\(key).\(section.rawValue)")
            }
            SettingsRowNotes(model: model, row: row)
        }
    }
}

/// The arrows that move a section of a list up or down.
private struct SectionMoveButtons: View {
    let index: Int
    let count: Int
    let move: (Int) -> Void

    var body: some View {
        Button { move(-1) } label: {
            Image(systemName: "chevron.up").accessibilityLabel(loc("settings.homeSections.moveUp"))
        }
        .buttonStyle(.borderless)
        .disabled(index == 0)
        .help(loc("settings.homeSections.moveUp"))
        Button { move(1) } label: {
            Image(systemName: "chevron.down").accessibilityLabel(loc("settings.homeSections.moveDown"))
        }
        .buttonStyle(.borderless)
        .disabled(index == count - 1)
        .help(loc("settings.homeSections.moveDown"))
    }
}

/// The Gallery collection folders with [Manage Collection…] (PANE-058, PANE-059).
struct GalleryCollectionRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BookmarkListRow(model: model, row: row)
            if let manage = model.environment.manageGalleryCollection {
                HStack {
                    Spacer()
                    Button(loc("settings.gallery.manage"), action: manage)
                }
            }
        }
    }
}

/// [Import Finder Sidebar…] (`nav.importFinderFavorites`, MAC-G030, D-69).
struct ImportFinderSidebarRow: View {
    let model: SettingsModel

    var body: some View {
        SettingsButtonRow(title: loc("settings.importFinderSidebar.help"), buttonTitle: loc("settings.importFinderSidebar"),
                          identifier: "settings.importFinderSidebar") {
            Task { await model.perform(.navImportFinderFavorites) }
        }
        .disabled(!model.canPerform(.navImportFinderFavorites))
    }
}

// MARK: - Files: Trash (DEV-101, DEV-102)

/// Each connected volume with its space available and the per-volume "Don't move items to the
/// Trash" switch (Recycle Bin Properties).
struct TrashVolumesRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.filesTrashRemoveImmediately.name
        let volumes = model.trashVolumes
        VStack(alignment: .leading, spacing: 6) {
            Text(SettingsStrings.plainLabel(for: key))
            if volumes.isEmpty {
                Text(loc("settings.trash.noVolumes")).foregroundStyle(.secondary)
            }
            ForEach(volumes) { volume in
                Toggle(isOn: Binding(
                    get: { volume.removesImmediately },
                    set: { value in if let uuid = volume.uuid { model.setRemovesImmediately(value, volumeUUID: uuid) } }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(volume.name)
                        Text([volume.spaceAvailable, volume.note].compactMap { $0 }.joined(separator: " "))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)
                .disabled(!volume.isEditable || !model.isEditable(key))
                .accessibilityIdentifier("setting.\(key).\(volume.id)")
            }
            SettingsRowNotes(model: model, row: row)
        }
    }
}

/// Each cloud with the pop-up "Free up space after uploading" (DEV-210) and, when a cloud does not
/// free space, the reason with [Try Again].
struct CloudSpaceRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.filesCloudFreeAfterUpload.name
        let clouds = model.cloudSpaceClouds
        VStack(alignment: .leading, spacing: 8) {
            Text(SettingsStrings.plainLabel(for: key))
            if clouds.isEmpty {
                Text(loc("settings.cloudSpace.noClouds")).foregroundStyle(.secondary)
            }
            ForEach(clouds) { cloud in
                VStack(alignment: .leading, spacing: 4) {
                    Picker(cloud.name, selection: Binding(get: { cloud.policy }, set: { model.setCloudFreePolicy($0, cloudID: cloud.id) })) {
                        ForEach(AppSettings.CloudFreePolicy.allCases, id: \.self) { Text(SettingsModel.title(of: $0)).tag($0) }
                    }
                    .disabled(!model.isEditable(key))
                    .accessibilityIdentifier("setting.\(key).\(cloud.id)")
                    if let problem = cloud.problem {
                        SettingsNote(text: problem, symbolName: "exclamationmark.triangle")
                        Button(loc("settings.cloudSpace.tryAgain")) { model.tryAgainToFreeSpace(cloudID: cloud.id) }
                            .controlSize(.small)
                            .accessibilityIdentifier("settings.cloudSpace.tryAgain.\(cloud.id)")
                    }
                }
            }
            SettingsRowNotes(model: model, row: row)
        }
    }
}

/// "Limit the Trash size to:" as a check box with a number of GB (`nil` = no limit).
struct TrashMaxSizeRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.filesTrashMaxSizeGB.name
        let limit = model.trashSizeLimit
        let range = model.numberRange(forKey: key)
        HStack {
            Toggle(isOn: Binding(get: { limit != nil }, set: { model.setTrashSizeLimit($0 ? 50 : nil) })) {
                SettingsRowLabel(model: model, row: row, title: SettingsStrings.plainLabel(for: key))
            }
            .toggleStyle(.checkbox)
            .accessibilityIdentifier("setting.\(key).enabled")
            Spacer()
            TextField(SettingsStrings.plainLabel(for: key), value: Binding(
                get: { Double(limit ?? 50) },
                set: { model.setTrashSizeLimit(Int(min(max($0, range.lowerBound), range.upperBound))) }
            ), format: .number.precision(.fractionLength(0)))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.trailing)
            .frame(width: 72)
            .disabled(limit == nil)
            .accessibilityIdentifier("setting.\(key)")
            Text(SettingsModel.unitTitle(.gigabytes)).foregroundStyle(.secondary)
        }
    }
}

/// The read-only 30-day row with [Open Finder Settings] (DEV-102).
struct TrashAutomaticRemovalRow: View {
    let model: SettingsModel

    var body: some View {
        SettingsButtonRow(title: model.trashAutomaticRemovalLine, buttonTitle: loc("settings.trash.openFinderSettings"),
                          identifier: "settings.trash.openFinderSettings") {
            model.environment.system.openFinderSettings()
        }
    }
}

// MARK: - Files: new items and context menus (OPS-098, DEV-120, CMD-194)

/// [Customize Templates…] and [Customize Send To…].
struct NewItemsButtonsRow: View {
    let model: SettingsModel

    var body: some View {
        HStack {
            Spacer()
            Button(loc("settings.newItems.templates")) { Task { await model.perform(.fileOpenTemplatesFolder) } }
                .disabled(!model.canPerform(.fileOpenTemplatesFolder))
                .accessibilityIdentifier("settings.newItems.templates")
            Button(loc("settings.newItems.sendTo")) { Task { await model.perform(.shareCustomizeSendTo) } }
                .disabled(!model.canPerform(.shareCustomizeSendTo))
                .accessibilityIdentifier("settings.newItems.sendTo")
        }
    }
}

/// The commands hidden from context menus: a check list where checked = shown.
struct HiddenContextMenuCommandsRow: View {
    let model: SettingsModel
    let row: SettingsRow

    var body: some View {
        let key = AppSettings.Keys.filesContextMenuHiddenCommands.name
        let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("settings.contextMenu.show"))
            LazyVGrid(columns: columns, alignment: .leading, spacing: 4) {
                ForEach(SettingsModel.hideableContextMenuCommands, id: \.self) { command in
                    Toggle(CommandCatalog.title(of: command), isOn: Binding(
                        get: { !model.isContextMenuCommandHidden(command) },
                        set: { model.setContextMenuCommand(command, hidden: !$0) }
                    ))
                    .toggleStyle(.checkbox)
                    .accessibilityIdentifier("setting.\(key).\(command.rawValue)")
                }
            }
            SettingsRowNotes(model: model, row: row)
        }
        .disabled(!model.isEditable(key))
    }
}

/// The preview of a file's context menu with the current options (CMD-194).
struct ContextMenuPreviewRow: View {
    let model: SettingsModel

    var body: some View {
        let lines = model.contextMenuPreview
        VStack(alignment: .leading, spacing: 4) {
            Text(loc("settings.contextMenu.preview")).font(.subheadline.weight(.semibold))
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    if line.isSeparator {
                        Divider().padding(.vertical, 2)
                    } else {
                        HStack(spacing: 4) {
                            Text(line.title)
                                .fontWeight(line.isDefault ? .semibold : .regular)
                                .foregroundStyle(line.isIconRow ? .secondary : .primary)
                            Spacer(minLength: 8)
                            if line.hasSubmenu {
                                Image(systemName: "chevron.right").imageScale(.small).foregroundStyle(.secondary).accessibilityHidden(true)
                            }
                        }
                        .padding(.leading, CGFloat(line.level) * 14)
                    }
                }
            }
            .font(.callout)
            .padding(8)
            .frame(maxWidth: 320, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(nsColor: .separatorColor)))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(loc("settings.contextMenu.preview"))
        }
    }
}
