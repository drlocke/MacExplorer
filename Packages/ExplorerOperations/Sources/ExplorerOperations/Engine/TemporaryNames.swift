import ExplorerCore
import Foundation
import Synchronization

/// Temp and backup names of the engine (OPS-G011): `.mx-<8 base32 characters of the operation
/// ID>-<6 base32 characters of a counter>.tmp` (backups end in `.bak`). They are independent of
/// the original name (never overflow `NAME_MAX`), valid on FAT, exFAT, NTFS and SMB, unique per
/// operation and hidden (leading dot plus `UF_HIDDEN`).
public final class TemporaryNames: Sendable {
    /// RFC 4648 base32 alphabet.
    static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")

    /// The 8-character operation part.
    public let operationPart: String
    private let counter: Mutex<Int>

    /// Names for the operation `operationID`.
    public init(operationID: UUID) {
        let bytes = withUnsafeBytes(of: operationID.uuid) { Array($0) }
        var bits: UInt64 = 0
        for byte in bytes.prefix(5) { bits = bits << 8 | UInt64(byte) }
        operationPart = Self.encode(bits, length: 8)
        counter = Mutex(0)
    }

    /// The next temp name.
    public func next(backup: Bool = false) -> String {
        let number = counter.withLock { value -> Int in
            value += 1
            return value
        }
        return Self.name(operationPart: operationPart, counter: number, backup: backup)
    }

    /// The name for a counter value.
    public static func name(operationPart: String, counter: Int, backup: Bool) -> String {
        ".mx-\(operationPart)-\(encode(UInt64(counter), length: 6)).\(backup ? "bak" : "tmp")"
    }

    /// Whether `name` has the shape of a MacExplorer temp or backup name (for views that show
    /// unknown matching files dimmed, OPS-G011).
    public static func isTemporaryName(_ name: String) -> Bool {
        let characters = Array(name.utf8)
        guard characters.count == 23, name.hasPrefix(".mx-"), name.hasSuffix(".tmp") || name.hasSuffix(".bak") else { return false }
        let valid = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567".utf8)
        let codePart = characters[4..<12]
        let counterPart = characters[13..<19]
        return characters[12] == UInt8(ascii: "-") && codePart.allSatisfy(valid.contains) && counterPart.allSatisfy(valid.contains)
    }

    /// The operation part of a temp name, `nil` for other names.
    public static func operationPart(of name: String) -> String? {
        guard isTemporaryName(name) else { return nil }
        return String(name.dropFirst(4).prefix(8))
    }

    /// The tooltip of unknown temp files: "Temporary file of a MacExplorer operation".
    public static var foreignTemporaryFileToolTip: String { loc("ops.temp.toolTip") }

    static func encode(_ value: UInt64, length: Int) -> String {
        var characters: [Character] = []
        var remaining = value
        for _ in 0..<length {
            characters.append(alphabet[Int(remaining & 31)])
            remaining >>= 5
        }
        return String(characters.reversed())
    }
}

/// The temp names of running and journaled operations (OPS-G011). `FileOperationCenter`
/// (ExplorerModel) reads it to hide these names from every listing, even with hidden items shown.
public final class TemporaryNameRegistry: Sendable {
    private let names = Mutex<[String: Set<String>]>([:])

    public init() {}

    /// Every temp name in use, keyed by the folder path that holds it.
    public var activeNames: [String: Set<String>] { names.withLock { $0 } }

    /// Whether `name` in `folderPath` belongs to a running or journaled operation.
    public func isActive(_ name: String, inFolder folderPath: String) -> Bool {
        names.withLock { $0[folderPath]?.contains(name) ?? false }
    }

    func register(_ name: String, inFolder folderPath: String) {
        _ = names.withLock { $0[folderPath, default: []].insert(name) }
    }

    func unregister(_ name: String, inFolder folderPath: String) {
        names.withLock { names in
            names[folderPath]?.remove(name)
            if names[folderPath]?.isEmpty == true { names[folderPath] = nil }
        }
    }
}
