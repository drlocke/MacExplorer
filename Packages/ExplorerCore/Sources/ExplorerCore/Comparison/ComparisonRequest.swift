import Foundation

/// One of the two sides of a comparison (CMP-001).
public enum ComparisonSide: String, Hashable, Codable, Sendable, CaseIterable {
    /// The left side.
    case left
    /// The right side.
    case right

    /// The opposite side.
    public var other: ComparisonSide { self == .left ? .right : .left }
}

/// What a comparison tab shows (CMP-001): two folders or two files, and the place inside them.
///
/// A file pair opened from a folder comparison keeps the two folders as its roots and names the
/// file by `innerPath`, so Up and the breadcrumbs lead back to the folder comparison.
public struct ComparisonRequest: Hashable, Codable, Sendable {
    /// The left folder or file.
    public var left: URL
    /// The right folder or file.
    public var right: URL
    /// The compared item inside the two folders ("Texts/Offer.md"); "" for the pair itself.
    public var innerPath: String

    /// A comparison of two items.
    public init(left: URL, right: URL, innerPath: String = "") {
        self.left = left
        self.right = right
        self.innerPath = Location.normalizedInnerPath(innerPath)
    }

    /// The root of one side.
    public func root(_ side: ComparisonSide) -> URL { side == .left ? left : right }

    /// The compared item of one side.
    public func url(_ side: ComparisonSide) -> URL {
        innerPath.isEmpty ? root(side) : root(side).appending(path: innerPath)
    }

    /// The same pair with the sides exchanged.
    public var swapped: ComparisonRequest { ComparisonRequest(left: right, right: left, innerPath: innerPath) }

    /// The comparison of an item inside this one.
    public func inner(_ relativePath: String) -> ComparisonRequest {
        ComparisonRequest(left: left, right: right, innerPath: innerPath.isEmpty ? relativePath : innerPath + "/" + relativePath)
    }

    /// The comparison one level up, `nil` at the pair itself.
    public var parent: ComparisonRequest? {
        guard !innerPath.isEmpty else { return nil }
        return ComparisonRequest(left: left, right: right, innerPath: innerPath.split(separator: "/").dropLast().joined(separator: "/"))
    }

    /// "Project ↔ Project Backup"; equal names are told apart by their parent folders. An inner
    /// item shows its own name.
    public var title: String {
        if let last = innerPath.split(separator: "/").last { return FileNameCodec.display(fromPOSIX: String(last)) }
        return "\(name(.left)) ↔ \(name(.right))"
    }

    /// The name of one root, with its parent folder when both roots have the same name.
    public func name(_ side: ComparisonSide) -> String {
        func own(_ url: URL) -> String {
            let name = url.standardizedFileURL.lastPathComponent
            return FileNameCodec.display(fromPOSIX: name.isEmpty ? "/" : name)
        }
        let url = root(side)
        guard own(left) == own(right) else { return own(url) }
        return "\(own(url)) (\(own(url.deletingLastPathComponent())))"
    }

    /// The identity for history and tab reuse.
    var identityKey: String {
        "comparison:" + Location.canonicalPath(left.path(percentEncoded: false)) + "|" + Location.canonicalPath(right.path(percentEncoded: false))
            + "#" + innerPath
    }
}
