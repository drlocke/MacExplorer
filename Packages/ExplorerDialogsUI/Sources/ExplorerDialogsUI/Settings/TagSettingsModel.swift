import ExplorerCore
import ExplorerModel
import ExplorerStores
import Foundation
import Observation

/// The tag management of Settings ▸ Navigation ▸ Tags (MAC-G022, MAC-G023): every registry tag
/// with its colour, name, "Show in navigation pane" and item count, plus the seven Favorite Tags
/// slots.
///
/// Renaming, recolouring and deleting a tag change every tagged item, so they run the tag
/// commands (`nav.renameTag`, `nav.tagColor`, `nav.deleteTag`), which write the items with
/// `PropertyWriter` jobs (progress, undo) and ask before deleting. The sidebar flag and the
/// favourite slots only change the registry (`TagRegistryStore`).
@MainActor
@Observable
public final class TagSettingsModel {
    /// The settings model (commands and alerts).
    @ObservationIgnored public let settings: SettingsModel
    /// The registry tags in registry order.
    public private(set) var entries: [TagRegistryEntry] = []
    /// Item counts by normalized tag name (`nil` until Spotlight answered).
    public private(set) var counts: [String: Int]?
    /// The message of the last refused edit ("A tag named “Red” already exists.").
    public private(set) var lastProblem: String?

    @ObservationIgnored private var changesTask: Task<Void, Never>?

    /// A model over the app's tag registry.
    public init(settings: SettingsModel) {
        self.settings = settings
        entries = settings.app.stores.tags.entries
        let stream = settings.app.stores.tags.changes()
        changesTask = Task { [weak self] in
            for await entries in stream {
                self?.entries = entries
            }
        }
    }

    isolated deinit {
        changesTask?.cancel()
    }

    private var store: TagRegistryStore { settings.app.stores.tags }

    /// Reads the item counts (Spotlight, `app.services.locations.tagUsage`).
    public func loadCounts() async {
        guard let usage = settings.app.services.locations.tagUsage else { return }
        let list = await usage.tagUsage()
        var map: [String: Int] = [:]
        for tag in list { map[TagRef(name: tag.name).normalizedName, default: 0] += tag.itemCount }
        counts = map
    }

    /// The item count of a tag, `nil` while unknown.
    public func count(of entry: TagRegistryEntry) -> Int? {
        counts.map { $0[entry.id] ?? 0 }
    }

    /// "12 items" / „12 Objekte“.
    public func countText(of entry: TagRegistryEntry) -> String {
        count(of: entry).map { loc("settings.tags.count \($0)") } ?? ""
    }

    private func context(for entry: TagRegistryEntry, payload: CommandPayload?) -> CommandContext {
        CommandContext(app: settings.app, surface: .dialog, clickedLocation: .tag(entry.tagRef), items: [], payload: payload)
    }

    /// Renames a tag on every tagged item (`nav.renameTag`); case-only renames work too.
    public func rename(_ entry: TagRegistryEntry, to newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != entry.name else { return }
        if let existing = store.entry(named: trimmed), existing.id != entry.id {
            lastProblem = loc("settings.tags.nameTaken \(trimmed)")
            return
        }
        lastProblem = nil
        _ = await settings.app.dispatcher.perform(.navRenameTag, in: context(for: entry, payload: .string(trimmed)))
        entries = store.entries
    }

    /// Recolours a tag on every tagged item (`nav.tagColor`).
    public func setColor(_ color: TagColor, for entry: TagRegistryEntry) async {
        guard color != entry.color else { return }
        _ = await settings.app.dispatcher.perform(.navTagColor, in: context(for: entry, payload: .integer(color.rawValue)))
        entries = store.entries
    }

    /// Deletes a tag from every tagged item after the confirmation (`nav.deleteTag`).
    public func delete(_ entry: TagRegistryEntry) async {
        _ = await settings.app.dispatcher.perform(.navDeleteTag, in: context(for: entry, payload: nil))
        entries = store.entries
    }

    /// Whether the tag commands can run (the Commands package registered them).
    public var canEditItems: Bool {
        guard let first = entries.first else { return true }
        return settings.app.dispatcher.isEnabled(.navDeleteTag, in: context(for: first, payload: nil))
    }

    /// Shows or hides a tag in the navigation pane (registry only).
    public func setShowInSidebar(_ shown: Bool, for entry: TagRegistryEntry) {
        store.setShowInSidebar(shown, for: entry.name)
        entries = store.entries
    }

    /// Adds a tag to the registry ("New Tag", no items change).
    @discardableResult
    public func addTag(named name: String, color: TagColor = .none) -> TagRegistryEntry? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard store.entry(named: trimmed) == nil else {
            lastProblem = loc("settings.tags.nameTaken \(trimmed)")
            return nil
        }
        lastProblem = nil
        let entry = store.add(trimmed, color: color)
        entries = store.entries
        return entry
    }

    // MARK: Favorite Tags (MAC-G022)

    /// The seven favourite slots (1 … 7) with their tags.
    public var favoriteSlots: [(slot: Int, entry: TagRegistryEntry?)] {
        TagRegistryStore.favoriteSlots.map { slot in (slot, entries.first { $0.favoriteSlot == slot }) }
    }

    /// Puts a tag into a slot (a drop on the strip); a tag already in the strip moves there.
    public func placeFavorite(_ name: String, inSlot slot: Int) {
        guard let entry = store.entry(named: name) else { return }
        if entry.favoriteSlot == nil {
            guard store.addToFavorites(entry.name) else {
                lastProblem = loc("settings.tags.favoritesFull")
                return
            }
        }
        store.moveFavorite(entry.name, toSlot: slot)
        lastProblem = nil
        entries = store.entries
    }

    /// Removes a tag from the strip (drag-out, context menu).
    public func removeFavorite(_ name: String) {
        store.removeFromFavorites(name)
        entries = store.entries
    }
}
