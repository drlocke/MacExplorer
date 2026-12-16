import ExplorerCore
import ExplorerSystem
import Foundation

/// Whether a menu binding can be pressed on the current keyboard layout (MENUS-G3).
public nonisolated enum ShortcutReachability: Hashable, Sendable {
    /// The binding fires for these physical chords.
    case reachable([PhysicalChord])
    /// No physical chord fires it (the character cannot be typed with these modifiers).
    case unreachable
    /// It shares a physical chord with the bindings of other commands.
    case ambiguous([PhysicalChord], with: [CommandID])

    /// The physical chords that fire the binding.
    public var physicalChords: [PhysicalChord] {
        switch self {
        case .reachable(let chords), .ambiguous(let chords, _): chords
        case .unreachable: []
        }
    }
}

/// The result of one probe run.
public nonisolated struct ShortcutReachabilityReport: Hashable, Sendable {
    /// One probed binding.
    public struct Entry: Hashable, Sendable {
        /// The command.
        public var command: CommandID
        /// The binding.
        public var shortcut: KeyShortcut
        /// The result.
        public var reachability: ShortcutReachability
    }

    /// The layout the probe ran on.
    public var layout: KeyboardLayoutInfo
    /// Every probed binding in catalog order.
    public var entries: [Entry]
    /// The physical chord → command table (the "Press a key" field matches with it).
    public var commandsByPhysicalChord: [PhysicalChord: CommandID]
    /// How long the run took.
    public var duration: Duration
    /// The number of synthesized key presses.
    public var eventCount: Int

    /// The entries of a command.
    public func entries(for command: CommandID) -> [Entry] {
        let id = CommandCatalog.canonicalID(for: command)
        return entries.filter { $0.command == id }
    }

    /// The reachability of one binding.
    public func reachability(of shortcut: KeyShortcut, for command: CommandID) -> ShortcutReachability? {
        let id = CommandCatalog.canonicalID(for: command)
        return entries.first { $0.command == id && $0.shortcut == shortcut }?.reachability
    }

    /// The bindings no key reaches (Settings ▸ Keyboard lists them with "Choose Another Shortcut…").
    public var unreachable: [Entry] { entries.filter { $0.reachability == .unreachable } }
}

/// The reachability probe (MENUS-G3): for every menu (`.character`) binding it synthesizes the key
/// presses of key codes 0x00–0x32 and the keypad 0x41–0x5C with each of the 16 ⌃⌥⇧⌘
/// combinations (Escape excluded, MENUS-G16), runs them through AppKit's key-equivalent matching
/// (``KeyEquivalentMatching``) and classifies each binding as reachable, unreachable or ambiguous.
/// A run takes well below 100 ms.
public final class ShortcutReachabilityProbe {
    /// The key codes the probe presses.
    public nonisolated static let keyCodes: [UInt16] = Array(0x00...0x32).filter { $0 != 0x35 } + Array(0x41...0x5C)

    /// The 16 modifier combinations.
    public nonisolated static let modifierCombinations: [KeyChord.Modifiers] = (0..<16).map { bits in
        var modifiers: KeyChord.Modifiers = []
        if bits & 1 != 0 { modifiers.insert(.control) }
        if bits & 2 != 0 { modifiers.insert(.option) }
        if bits & 4 != 0 { modifiers.insert(.shift) }
        if bits & 8 != 0 { modifiers.insert(.command) }
        return modifiers
    }

    /// Every physical chord the probe presses.
    public nonisolated static var probedChords: [PhysicalChord] {
        keyCodes.flatMap { code in modifierCombinations.map { PhysicalChord(keyCode: code, modifiers: $0) } }
    }

    private let matcher: any KeyEquivalentMatching

    /// A probe over a matcher.
    public init(matcher: any KeyEquivalentMatching) {
        self.matcher = matcher
    }

    /// Probes the menu bindings of `resolver` on `layout`.
    public func run(resolver: EffectiveShortcutResolver, layout: KeyboardLayoutInfo) -> ShortcutReachabilityReport {
        run(bindings: Self.bindings(of: resolver), layout: layout)
    }

    /// The menu (`.character`) bindings of `resolver` in catalog order, one per command and chord;
    /// with a `layout`, only the bindings installed on it (MENUS-G14,
    /// `EffectiveShortcutResolver.installedShortcuts(for:layout:)`).
    public nonisolated static func bindings(of resolver: EffectiveShortcutResolver, layout: KeyboardLayoutTraits? = nil) -> [(command: CommandID, shortcut: KeyShortcut)] {
        var bindings: [(command: CommandID, shortcut: KeyShortcut)] = []
        for descriptor in CommandCatalog.descriptors {
            let shortcuts = layout.map { resolver.installedShortcuts(for: descriptor.id, layout: $0) } ?? resolver.shortcuts(for: descriptor.id)
            for shortcut in shortcuts where shortcut.isMenuKeyEquivalent {
                if !bindings.contains(where: { $0.command == descriptor.id && $0.shortcut.chord == shortcut.chord }) {
                    bindings.append((descriptor.id, shortcut))
                }
            }
        }
        return bindings
    }

    /// Probes explicit bindings.
    public func run(bindings: [(command: CommandID, shortcut: KeyShortcut)], layout: KeyboardLayoutInfo) -> ShortcutReachabilityReport {
        let clock = ContinuousClock()
        let start = clock.now
        let shortcuts = bindings.map(\.shortcut)
        let (matches, eventCount) = matcher.matchAll(shortcuts, chords: Self.probedChords)
        var first: [PhysicalChord: Int] = [:]
        var fired: [Int: [PhysicalChord]] = [:]
        var secondary: [PhysicalChord: Set<CommandID>] = [:]
        for (chord, indices) in matches {
            guard let index = indices.first else { continue }
            first[chord] = index
            fired[index, default: []].append(chord)
            // A binding of another command behind the first one shares its physical chord.
            guard indices.count > 1 else { continue }
            let otherIndex = indices[1]
            if bindings[otherIndex].command != bindings[index].command {
                secondary[chord, default: []].insert(bindings[otherIndex].command)
                fired[otherIndex, default: []].append(chord)
                secondary[chord, default: []].insert(bindings[index].command)
            }
        }
        var entries: [ShortcutReachabilityReport.Entry] = []
        var table: [PhysicalChord: CommandID] = [:]
        for (index, binding) in bindings.enumerated() {
            let physical = (fired[index] ?? []).sorted { ($0.keyCode, $0.modifiers.rawValue) < ($1.keyCode, $1.modifiers.rawValue) }
            let others = Set(physical.flatMap { secondary[$0] ?? [] }).subtracting([binding.command])
            let reachability: ShortcutReachability
            if physical.isEmpty {
                reachability = .unreachable
            } else if !others.isEmpty {
                reachability = .ambiguous(physical, with: others.sorted())
            } else {
                reachability = .reachable(physical)
            }
            for chord in physical where table[chord] == nil && first[chord] == index { table[chord] = binding.command }
            entries.append(ShortcutReachabilityReport.Entry(command: binding.command, shortcut: binding.shortcut, reachability: reachability))
        }
        let duration = clock.now - start
        if duration > .milliseconds(100) {
            let milliseconds = duration.components.seconds * 1_000 + duration.components.attoseconds / 1_000_000_000_000_000
            Log.app.notice("Shortcut probe took \(milliseconds, privacy: .public) ms")
        }
        return ShortcutReachabilityReport(layout: layout, entries: entries, commandsByPhysicalChord: table, duration: duration, eventCount: eventCount)
    }
}
