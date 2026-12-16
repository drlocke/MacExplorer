import CoreGraphics
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The pure layout of the command bar (CMD-001, Appendix A §6.4): collapse stages, overflow
/// order, separators and the items that never overflow.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct CommandBarArrangementTests {
    /// Buttons 30 pt icon-only, 90 pt with a label.
    private func width(_ command: CommandID, _ presentation: CommandBarLayout.Presentation) -> CGFloat {
        presentation == .iconOnly ? 30 : 90
    }

    private let items = CommandBarLayout.defaultItems

    private func slots(contextual: [CommandBarLayout.ContextualItem] = []) -> [CommandBarArrangement.Slot] {
        CommandBarArrangement.slots(items: items, contextual: contextual)
    }

    private func images() -> [CommandBarLayout.ContextualItem] {
        CommandBarLayout.contextualItems(for: .init(location: .folder, facts: [.allImages, .hasSelection]))
    }

    @Test func wideBarsShowEveryLabelInWindows11Order() {
        let result = CommandBarArrangement.layout(slots: slots(), items: items, width: 2_000, mode: .automatic, buttonWidth: width)
        #expect(result.collapseStage == 0)
        #expect(result.overflowed.isEmpty)
        let ordered = result.frames.sorted { $0.value.lowerBound < $1.value.lowerBound }.map(\.key)
        #expect(ordered == items)
        // The clipboard group and "…" are always icon-only; New, Sort, View, Filter, Details show labels.
        for command in CommandBarLayout.clipboardGroup + [.viewSeeMore] { #expect(result.presentations[command] == .iconOnly) }
        for command in [CommandID.fileNewMenu, .sortMenu, .viewLayoutMenu, .viewFilterMenu, .viewDetailsPane] {
            #expect(result.presentations[command] == .iconAndLabel)
        }
        // Separators between New | clipboard | view menus; none before the flexible space.
        #expect(result.separators.count == 2)
        // "…" and Details sit at the trailing edge.
        let details = result.frames[.viewDetailsPane]
        #expect(details?.upperBound == 2_000 - CommandBarArrangement.Metrics().horizontalPadding)
    }

    @Test func narrowingCollapsesContextualLabelsFirstThenTheMenusThenDetails() {
        let contextual = images()
        let bar = slots(contextual: contextual)
        var previousStage = 0
        var seen: [Int: CommandBarArrangement.Result] = [:]
        for barWidth in stride(from: 2_000, through: 300, by: -10) {
            let result = CommandBarArrangement.layout(slots: bar, items: items, width: CGFloat(barWidth), mode: .automatic, buttonWidth: width)
            #expect(result.collapseStage >= previousStage, "stages only grow while narrowing")
            previousStage = result.collapseStage
            if seen[result.collapseStage] == nil { seen[result.collapseStage] = result }
        }
        #expect(Set(seen.keys) == [0, 1, 2, 3])
        let stage1 = seen[1]
        #expect(stage1?.presentations[.imageRotateLeft] == .iconOnly)
        #expect(stage1?.presentations[.sortMenu] == .iconAndLabel)
        let stage2 = seen[2]
        #expect(stage2?.presentations[.sortMenu] == .iconOnly)
        #expect(stage2?.presentations[.viewDetailsPane] == .iconAndLabel)
        let stage3 = seen[3]
        #expect(stage3?.presentations[.viewDetailsPane] == .iconOnly)
    }

    @Test func overflowMovesContextualItemsFromTheRightThenFilterViewSort() {
        let contextual = images()
        let bar = slots(contextual: contextual)
        let result = CommandBarArrangement.layout(slots: bar, items: items, width: 420, mode: .automatic, buttonWidth: width)
        #expect(!result.overflowed.isEmpty)
        // Bar order in the result, contextual first in the overflow order.
        let order = CommandBarLayout.overflowOrder(items: items, contextual: contextual.map(\.command))
        let expectedPrefix = Array(order.prefix(result.overflowed.count))
        #expect(Set(result.overflowed) == Set(expectedPrefix))
        for command in CommandBarLayout.neverOverflow { #expect(!result.overflowed.contains(command)) }
        // Overflowed items have no frame; the separator of the contextual group disappears with it.
        for command in result.overflowed { #expect(result.frames[command] == nil) }
    }

    @Test func tooNarrowBarsNeverOverflowTheFixedItems() {
        let result = CommandBarArrangement.layout(slots: slots(contextual: images()), items: items, width: 50, mode: .automatic, buttonWidth: width)
        #expect(Set(result.overflowed) == Set([CommandID.viewFilterMenu, .viewLayoutMenu, .sortMenu, .imageSetDesktopPicture, .imageRotateLeft, .imageRotateRight]))
        for command in CommandBarLayout.neverOverflow { #expect(result.frames[command] != nil) }
    }

    @Test func iconsOnlyAndAlwaysShowLabelsSkipTheCollapseStages() {
        let icons = CommandBarArrangement.layout(slots: slots(), items: items, width: 2_000, mode: .iconsOnly, buttonWidth: width)
        #expect(icons.presentations.values.allSatisfy { $0 == .iconOnly })
        let labels = CommandBarArrangement.layout(slots: slots(), items: items, width: 700, mode: .alwaysShowLabels, buttonWidth: width)
        #expect(labels.collapseStage == 0)
        #expect(labels.presentations[.sortMenu] == .iconAndLabel || labels.overflowed.contains(.sortMenu))
        #expect(labels.presentations[.editCut] == .iconOnly)
    }

    @Test func contextualGroupsGetSeparatorsBetweenGroups() {
        let contextual = CommandBarLayout.contextualItems(for: .init(location: .folder, facts: [.allImages, .archiveSelected, .hasSelection]))
        let bar = CommandBarArrangement.slots(items: items, contextual: contextual)
        let commands = bar.compactMap { slot -> CommandID? in
            if case .command(let id, true) = slot { return id }
            return nil
        }
        #expect(commands == [.archiveExtractAll, .imageSetDesktopPicture, .imageRotateLeft, .imageRotateRight])
        let archiveIndex = bar.firstIndex(of: .command(.archiveExtractAll, isContextual: true)) ?? 0
        #expect(bar[archiveIndex + 1] == .separator)
    }

    @Test func aPlainFolderHasNoContextualSeparator() {
        let bar = slots()
        #expect(!bar.contains { if case .command(_, true) = $0 { true } else { false } })
        let result = CommandBarArrangement.layout(slots: bar, items: items, width: 2_000, mode: .automatic, buttonWidth: width)
        #expect(result.separators.count == 2)
    }
}
