import Foundation

/// Which tab becomes active when tabs close or move (TAB-006, TAB-010, TAB-011, TAB-016) — the
/// WinUI `TabView` rule that Safari and Chrome share.
public enum TabSelectionRules {
    /// The index of the active tab after the tab at `index` closes.
    ///
    /// Closing the active tab activates the tab that now sits at the same index (the right
    /// neighbour); closing the last tab activates the new last tab (the left neighbour); closing
    /// an inactive tab keeps the same tab active (its index shifts when the closed tab was left
    /// of it). Returns `nil` when no tab remains or the input is out of range.
    ///
    /// - Parameters:
    ///   - index: the closed tab's index before removal.
    ///   - count: the number of tabs before removal.
    ///   - selected: the active tab's index before removal.
    public static func nextSelection(afterRemoving index: Int, count: Int, selected: Int) -> Int? {
        guard count > 1, (0..<count).contains(index), (0..<count).contains(selected) else { return nil }
        if index == selected { return min(index, count - 2) }
        return index < selected ? selected - 1 : selected
    }

    /// The index of the active tab after several tabs close at once.
    ///
    /// When the active tab survives it stays active; otherwise `preferred` (the target of Close
    /// Other Tabs or Close Tabs to the Right) becomes active if it survives, else the first
    /// surviving tab at or after the old active index, else the last surviving tab. Returns the
    /// index in the remaining tabs, or `nil` when none remains.
    public static func nextSelection(afterRemoving indices: Set<Int>, count: Int, selected: Int, preferred: Int? = nil) -> Int? {
        let removed = indices.filter { (0..<count).contains($0) }
        guard count > removed.count, (0..<count).contains(selected) else { return nil }
        func newIndex(_ old: Int) -> Int { old - removed.filter { $0 < old }.count }
        if !removed.contains(selected) { return newIndex(selected) }
        if let preferred, (0..<count).contains(preferred), !removed.contains(preferred) { return newIndex(preferred) }
        if let after = (selected..<count).first(where: { !removed.contains($0) }) { return newIndex(after) }
        if let before = (0..<selected).last(where: { !removed.contains($0) }) { return newIndex(before) }
        return nil
    }

    /// The tabs Close Other Tabs removes (every tab except `target`, TAB-010).
    public static func indicesForCloseOthers(target: Int, count: Int) -> Set<Int> {
        guard (0..<count).contains(target) else { return [] }
        return Set((0..<count).filter { $0 != target })
    }

    /// The tabs Close Tabs to the Right removes (every tab after `target`, TAB-011; in
    /// right-to-left layouts the same logical tabs).
    public static func indicesForCloseToRight(target: Int, count: Int) -> Set<Int> {
        guard (0..<count).contains(target), target + 1 < count else { return [] }
        return Set((target + 1)..<count)
    }

    /// The active index after a tab moved from `source` to `destination` (reorder, Move Tab
    /// Left/Right): the active tab stays active wherever it moves.
    public static func selectionAfterMove(from source: Int, to destination: Int, count: Int, selected: Int) -> Int {
        guard (0..<count).contains(source), (0..<count).contains(selected) else { return selected }
        let target = min(max(destination, 0), count - 1)
        if selected == source { return target }
        if source < selected, target >= selected { return selected - 1 }
        if source > selected, target <= selected { return selected + 1 }
        return selected
    }

    /// Next/previous tab with wrap-around (TAB-013); `nil` with fewer than two tabs.
    public static func adjacentIndex(from selected: Int, count: Int, forward: Bool) -> Int? {
        guard count > 1, (0..<count).contains(selected) else { return nil }
        return forward ? (selected + 1) % count : (selected - 1 + count) % count
    }

    /// ⌘1…⌘9 (TAB-014): the tab for `number` (1-based), or `nil` beyond the tab count.
    /// With `ninthSelectsLast`, ⌘9 selects the last tab.
    public static func index(forShortcutNumber number: Int, count: Int, ninthSelectsLast: Bool) -> Int? {
        guard (1...9).contains(number), count > 0 else { return nil }
        if number == 9, ninthSelectsLast { return count - 1 }
        return number <= count ? number - 1 : nil
    }
}
