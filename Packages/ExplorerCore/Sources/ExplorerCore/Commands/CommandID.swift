import Foundation

/// The stable identity of a user command (Appendix A §2), for example `"edit.cut"`.
///
/// Every menu item, command bar button, context menu entry, toolbar item and key binding refers
/// to a command by its ID. The well-known IDs are generated into `CommandID+Catalog.swift` from
/// Appendix A; their descriptions (titles, symbols, shortcuts) live in `CommandCatalog`.
public struct CommandID: RawRepresentable, Hashable, Codable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    /// The dotted identifier (`edit.cut`).
    public var rawValue: String
    /// An ID from its string.
    public init(rawValue: String) { self.rawValue = rawValue }
    /// An ID from its string (`CommandID("edit.cut")`).
    public init(_ rawValue: String) { self.rawValue = rawValue }
    /// An ID from a string literal.
    public init(stringLiteral value: String) { rawValue = value }

    /// The category prefix ("edit" for "edit.cut").
    public var category: String {
        rawValue.split(separator: ".", maxSplits: 1).first.map(String.init) ?? rawValue
    }

    public var description: String { rawValue }
}

extension CommandID: Comparable {
    public static func < (lhs: CommandID, rhs: CommandID) -> Bool { lhs.rawValue < rhs.rawValue }
}
