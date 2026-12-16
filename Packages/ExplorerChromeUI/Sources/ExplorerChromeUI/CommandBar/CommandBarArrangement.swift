import CoreGraphics
import ExplorerCore
import Foundation

/// The pure layout of the command bar (CMD-001, Appendix A §6.4): which buttons show a label,
/// which move into See more (…), and the frames of every slot for a given width.
///
/// As the window narrows, the Automatic label mode walks through the collapse stages of Core's
/// `CommandBarLayout.presentation(of:isContextual:mode:collapseStage:)` (contextual labels, then
/// New/Sort/View/Filter, then Details); after the last stage items move into "…" in
/// `CommandBarLayout.overflowOrder(items:contextual:)`. New, the clipboard group, "…" and Details
/// never overflow. The other label modes skip the collapse stages. A separator only appears
/// between two visible slots.
public nonisolated struct CommandBarArrangement: Hashable, Sendable {
    /// One slot of the bar before layout.
    public enum Slot: Hashable, Sendable {
        /// A command button; `isContextual` for the §6.2 groups.
        case command(CommandID, isContextual: Bool)
        /// A separator between groups.
        case separator
        /// The flexible space before "…" and Details.
        case flexibleSpace
    }

    /// The metrics of the bar.
    public struct Metrics: Hashable, Sendable {
        /// The leading and trailing padding.
        public var horizontalPadding: CGFloat = 8
        /// The gap between two buttons.
        public var spacing: CGFloat = 2
        /// The width of a separator slot (line and margins).
        public var separatorWidth: CGFloat = 13
        /// The smallest flexible space.
        public var minimumFlexibleSpace: CGFloat = 8

        /// The standard metrics.
        public init() {}
    }

    /// The result.
    public struct Result: Hashable, Sendable {
        /// The collapse stage that was needed (0 = full labels).
        public var collapseStage: Int
        /// How each visible button is drawn.
        public var presentations: [CommandID: CommandBarLayout.Presentation]
        /// The commands that moved into "…", in bar order.
        public var overflowed: [CommandID]
        /// The frame of each visible command (x and width; the bar sets the height).
        public var frames: [CommandID: ClosedRange<CGFloat>]
        /// The x positions of the visible separators.
        public var separators: [CGFloat]
        /// The width the visible content needs (without the flexible space).
        public var requiredWidth: CGFloat
    }

    /// Lays out slots for `width`.
    ///
    /// - Parameters:
    ///   - slots: the bar in order (Core's arrangement with the contextual groups expanded).
    ///   - items: the base items (for the overflow order).
    ///   - width: the available width.
    ///   - mode: `view.commandBarLabels`.
    ///   - metrics: paddings and spacings.
    ///   - buttonWidth: the width of a command drawn with a presentation.
    public static func layout(slots: [Slot], items: [CommandID], width: CGFloat, mode: CommandBarLayout.LabelMode, metrics: Metrics = Metrics(),
                              buttonWidth: (CommandID, CommandBarLayout.Presentation) -> CGFloat) -> Result {
        let contextual = slots.compactMap { slot -> CommandID? in
            if case .command(let id, true) = slot { return id }
            return nil
        }
        let stages: [Int] = mode == .automatic ? Array(0...CommandBarLayout.lastLabelStage) : [0]
        var overflowed: [CommandID] = []
        let overflowOrder = CommandBarLayout.overflowOrder(items: items, contextual: contextual)
        var stageIndex = 0
        while true {
            let stage = stages[stageIndex]
            let attempt = place(slots: slots, width: width, mode: mode, stage: stage, overflowed: Set(overflowed), metrics: metrics, buttonWidth: buttonWidth)
            if attempt.requiredWidth <= width { return withOverflow(attempt, overflowed: overflowed, slots: slots) }
            if stageIndex + 1 < stages.count {
                stageIndex += 1
                continue
            }
            guard let next = overflowOrder.first(where: { !overflowed.contains($0) }) else {
                return withOverflow(attempt, overflowed: overflowed, slots: slots)
            }
            overflowed.append(next)
        }
    }

    private static func withOverflow(_ result: Result, overflowed: [CommandID], slots: [Slot]) -> Result {
        var result = result
        let order = slots.compactMap { slot -> CommandID? in
            if case .command(let id, _) = slot { return id }
            return nil
        }
        result.overflowed = order.filter { overflowed.contains($0) }
        return result
    }

    private static func place(slots: [Slot], width: CGFloat, mode: CommandBarLayout.LabelMode, stage: Int, overflowed: Set<CommandID>, metrics: Metrics,
                              buttonWidth: (CommandID, CommandBarLayout.Presentation) -> CGFloat) -> Result {
        // Visible slots: overflowed commands disappear, separators need a visible neighbour on
        // both sides within the leading part.
        var visible: [Slot] = []
        for slot in slots {
            switch slot {
            case .command(let id, _):
                if !overflowed.contains(id) { visible.append(slot) }
            case .separator:
                if let last = visible.last, case .command = last { visible.append(slot) }
            case .flexibleSpace:
                if let last = visible.last, last == .separator { visible.removeLast() }
                visible.append(slot)
            }
        }
        while let last = visible.last, last == .separator { visible.removeLast() }

        var presentations: [CommandID: CommandBarLayout.Presentation] = [:]
        var widths: [Int: CGFloat] = [:]
        var fixed: CGFloat = metrics.horizontalPadding * 2
        var previousWasButton = false
        for (index, slot) in visible.enumerated() {
            switch slot {
            case .command(let id, let isContextual):
                let presentation = CommandBarLayout.presentation(of: id, isContextual: isContextual, mode: mode, collapseStage: stage)
                presentations[id] = presentation
                let buttonWidth = buttonWidth(id, presentation)
                widths[index] = buttonWidth
                fixed += buttonWidth
                // Adjacent buttons are spaced; separators and the flexible space bring their own room.
                if previousWasButton { fixed += metrics.spacing }
                previousWasButton = true
            case .separator:
                widths[index] = metrics.separatorWidth
                fixed += metrics.separatorWidth
                previousWasButton = false
            case .flexibleSpace:
                fixed += metrics.minimumFlexibleSpace
                previousWasButton = false
            }
        }
        let flexible = max(metrics.minimumFlexibleSpace, width - fixed + metrics.minimumFlexibleSpace)

        var frames: [CommandID: ClosedRange<CGFloat>] = [:]
        var separators: [CGFloat] = []
        var x = metrics.horizontalPadding
        previousWasButton = false
        for (index, slot) in visible.enumerated() {
            switch slot {
            case .command(let id, _):
                if previousWasButton { x += metrics.spacing }
                let buttonWidth = widths[index] ?? 0
                frames[id] = x...(x + buttonWidth)
                x += buttonWidth
                previousWasButton = true
            case .separator:
                separators.append(x + metrics.separatorWidth / 2)
                x += metrics.separatorWidth
                previousWasButton = false
            case .flexibleSpace:
                x += flexible
                previousWasButton = false
            }
        }
        return Result(collapseStage: stage, presentations: presentations, overflowed: [], frames: frames, separators: separators, requiredWidth: fixed)
    }

    /// The slots of a bar: Core's arrangement with the contextual group expanded.
    public static func slots(items: [CommandID], contextual: [CommandBarLayout.ContextualItem]) -> [Slot] {
        var result: [Slot] = []
        for element in CommandBarLayout.arrangement(of: items, hasContextualGroups: !contextual.isEmpty) {
            switch element {
            case .command(let id): result.append(.command(id, isContextual: false))
            case .separator: result.append(.separator)
            case .flexibleSpace: result.append(.flexibleSpace)
            case .contextualGroups:
                // Location groups first, then selection groups, with a separator between groups.
                var previousGroup: CommandBarLayout.ContextualGroup?
                for item in contextual {
                    if let previousGroup, previousGroup != item.group { result.append(.separator) }
                    result.append(.command(item.command, isContextual: true))
                    previousGroup = item.group
                }
            }
        }
        return result
    }
}
