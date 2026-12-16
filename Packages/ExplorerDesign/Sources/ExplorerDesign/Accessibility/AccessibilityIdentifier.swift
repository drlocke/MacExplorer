import Foundation

/// The `accessibilityIdentifier` scheme for the hosted AppTests and Accessibility Inspector
/// (A11Y-G001). Identifiers are never localized and identical in every language.
public nonisolated enum AccessibilityIdentifier {
    /// The item list.
    public static let fileList = "fileList"

    /// An item of the item list: `fileList.item.<fileID>`.
    public static func fileListItem(_ fileID: String) -> String { "fileList.item." + fileID }

    /// A navigation pane node: `navPane.node.<pathHash>`.
    public static func navigationPaneNode(pathHash: String) -> String { "navPane.node.\(pathHash)" }

    /// A breadcrumb segment: `breadcrumb.segment.<index>`.
    public static func breadcrumbSegment(_ index: Int) -> String { "breadcrumb.segment.\(index)" }

    /// A tab: `tabStrip.tab.<tabID>`.
    public static func tab(_ tabID: String) -> String { "tabStrip.tab.\(tabID)" }

    /// A command-bar button: `commandBar.<commandID>`.
    public static func commandBarButton(_ command: String) -> String { "commandBar.\(command)" }

    /// A progress row: `progress.row.<jobID>`.
    public static func progressRow(_ jobID: String) -> String { "progress.row.\(jobID)" }

    /// The choices of the Replace or Skip Files dialog.
    public enum ConflictChoice: String, CaseIterable, Sendable {
        /// Replace the files in the destination.
        case replace
        /// Skip these files.
        case skip
        /// Let me decide for each file.
        case decide
    }

    /// A conflict choice: `conflict.choice.replace|skip|decide`.
    public static func conflictChoice(_ choice: ConflictChoice) -> String { "conflict.choice.\(choice.rawValue)" }

    /// The tabs of the Properties window.
    public enum PropertiesTab: String, CaseIterable, Sendable {
        /// General, Security, Details, Previous Versions, Customize, Alias/Link and Volume.
        case general, security, details, versions, customize, alias, volume
    }

    /// A Properties tab: `properties.tab.<tab>`.
    public static func propertiesTab(_ tab: PropertiesTab) -> String { "properties.tab.\(tab.rawValue)" }

    /// A stable, non-reversible identity for paths (navigation pane nodes, items without an
    /// inode): the 64-bit FNV-1a hash of the UTF-8 string in lower-case hexadecimal without
    /// leading zeros.
    ///
    /// The first accessibility children of a large folder hash every item (100 000 in the
    /// largest folders, GATE-R1), so the bytes are read from contiguous storage and the digits
    /// written into a fixed buffer.
    public static func stableHash(_ text: String) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        var text = text
        text.withUTF8 { bytes in
            // A pointer loop instead of the buffer's iterator: unoptimized builds (the hosted
            // tests) call the generic iterator once per byte.
            guard var byte = bytes.baseAddress else { return }
            let end = byte + bytes.count
            while byte < end {
                hash = (hash ^ UInt64(byte.pointee)) &* 0x0000_0100_0000_01B3
                byte += 1
            }
        }
        return hexadecimal(hash)
    }

    /// `String(value, radix: 16)` without its generic formatting.
    static func hexadecimal(_ value: UInt64) -> String {
        guard value != 0 else { return "0" }
        let digits: StaticString = "0123456789abcdef"
        return withUnsafeTemporaryAllocation(of: UInt8.self, capacity: 16) { buffer in
            var remaining = value
            var index = 16
            while remaining != 0 {
                index -= 1
                buffer[index] = digits.utf8Start[Int(remaining & 0xF)]
                remaining >>= 4
            }
            return String(decoding: UnsafeBufferPointer(rebasing: buffer[index...]), as: UTF8.self)
        }
    }
}
