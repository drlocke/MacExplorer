import Darwin
import ExplorerCore
import Foundation

// The vocabulary of the Advanced Security entry editor (PANE-121, PANE-123, DEV-159): the seven
// Windows "Applies to" choices, the fourteen advanced rights with their Windows titles, and the
// entries of an item with the folder each inherited entry comes from.

public extension ACLEntrySpec {
    /// The Windows "Applies to" choices of a folder entry and their inheritance flags.
    enum AppliesTo: String, Hashable, Codable, Sendable, CaseIterable {
        case thisFolderOnly
        case thisFolderSubfoldersAndFiles
        case thisFolderAndSubfolders
        case thisFolderAndFiles
        case subfoldersAndFilesOnly
        case subfoldersOnly
        case filesOnly

        /// The inheritance flags of the choice (`limit_inherit` and `inherited` are separate).
        public var inheritance: Inheritance {
            switch self {
            case .thisFolderOnly: []
            case .thisFolderSubfoldersAndFiles: [.fileInherit, .directoryInherit]
            case .thisFolderAndSubfolders: [.directoryInherit]
            case .thisFolderAndFiles: [.fileInherit]
            case .subfoldersAndFilesOnly: [.fileInherit, .directoryInherit, .onlyInherit]
            case .subfoldersOnly: [.directoryInherit, .onlyInherit]
            case .filesOnly: [.fileInherit, .onlyInherit]
            }
        }

        /// The choice of an entry's inheritance flags. `only_inherit` without an inheritance flag
        /// (which applies to nothing) reads as "This folder only".
        public init(inheritance: Inheritance) {
            let relevant = inheritance.intersection([.fileInherit, .directoryInherit, .onlyInherit])
            self = Self.allCases.first { $0.inheritance == relevant } ?? .thisFolderOnly
        }

        /// "This folder, subfolders and files" / „Diesen Ordner, Unterordner und Dateien“ …
        public var localizedTitle: String {
            switch self {
            case .thisFolderOnly: loc("permissions.appliesTo.thisFolderOnly")
            case .thisFolderSubfoldersAndFiles: loc("permissions.appliesTo.thisFolderSubfoldersAndFiles")
            case .thisFolderAndSubfolders: loc("permissions.appliesTo.thisFolderAndSubfolders")
            case .thisFolderAndFiles: loc("permissions.appliesTo.thisFolderAndFiles")
            case .subfoldersAndFilesOnly: loc("permissions.appliesTo.subfoldersAndFilesOnly")
            case .subfoldersOnly: loc("permissions.appliesTo.subfoldersOnly")
            case .filesOnly: loc("permissions.appliesTo.filesOnly")
            }
        }
    }

    /// The "Applies to" choice of the entry.
    var appliesTo: AppliesTo {
        get { AppliesTo(inheritance: inheritance) }
        set {
            inheritance.subtract([.fileInherit, .directoryInherit, .onlyInherit])
            inheritance.formUnion(newValue.inheritance)
        }
    }

    /// "Only apply these permissions to objects and/or containers within this container".
    var appliesOnlyWithinThisContainer: Bool {
        get { inheritance.contains(.limitInherit) }
        set { if newValue { inheritance.insert(.limitInherit) } else { inheritance.remove(.limitInherit) } }
    }

    /// The Windows access summary of the entry: Full control, Modify, Read & execute, Read,
    /// Write or Special (the "Access" column of the entry list).
    var accessSummary: AccessSummary { AccessSummary(rights) }
}

public extension ACLEntrySpec.Rights {
    /// The fourteen rights of the advanced entry editor, in Windows order.
    enum Advanced: String, Hashable, Codable, Sendable, CaseIterable {
        case fullControl
        case traverseExecute
        case listRead
        case readAttributes
        case readExtendedAttributes
        case createFilesWriteData
        case createFoldersAppendData
        case writeAttributes
        case writeExtendedAttributes
        case deleteSubfoldersAndFiles
        case delete
        case readPermissions
        case changePermissions
        case takeOwnership

        /// The rights the entry stands for (Full control: all of them).
        public var rights: ACLEntrySpec.Rights {
            switch self {
            case .fullControl: .fullControl
            case .traverseExecute: .execute
            case .listRead: .readData
            case .readAttributes: .readAttributes
            case .readExtendedAttributes: .readExtendedAttributes
            case .createFilesWriteData: .writeData
            case .createFoldersAppendData: .append
            case .writeAttributes: .writeAttributes
            case .writeExtendedAttributes: .writeExtendedAttributes
            case .deleteSubfoldersAndFiles: .deleteChild
            case .delete: .delete
            case .readPermissions: .readSecurity
            case .changePermissions: .writeSecurity
            case .takeOwnership: .changeOwner
            }
        }

        /// The Windows title ("Traverse folder / execute file" / „Ordner durchsuchen / Datei ausführen“).
        public var localizedTitle: String {
            switch self {
            case .fullControl: loc("permissions.right.fullControl")
            case .traverseExecute: loc("permissions.right.traverseExecute")
            case .listRead: loc("permissions.right.listRead")
            case .readAttributes: loc("permissions.right.readAttributes")
            case .readExtendedAttributes: loc("permissions.right.readExtendedAttributes")
            case .createFilesWriteData: loc("permissions.right.createFilesWriteData")
            case .createFoldersAppendData: loc("permissions.right.createFoldersAppendData")
            case .writeAttributes: loc("permissions.right.writeAttributes")
            case .writeExtendedAttributes: loc("permissions.right.writeExtendedAttributes")
            case .deleteSubfoldersAndFiles: loc("permissions.right.deleteSubfoldersAndFiles")
            case .delete: loc("permissions.right.delete")
            case .readPermissions: loc("permissions.right.readPermissions")
            case .changePermissions: loc("permissions.right.changePermissions")
            case .takeOwnership: loc("permissions.right.takeOwnership")
            }
        }

        /// Whether the check box is checked for `rights`.
        public func isChecked(in rights: ACLEntrySpec.Rights) -> Bool {
            rights.isSuperset(of: self.rights)
        }
    }
}

/// The Windows access summary of an entry's rights (the "Access" column).
public enum AccessSummary: String, Hashable, Codable, Sendable, CaseIterable {
    case fullControl
    case modify
    case readAndExecute
    case read
    case write
    case special

    /// Read & execute: read plus execute (traverse).
    static let readAndExecuteRights: ACLEntrySpec.Rights = ACLEntrySpec.Rights.read.union(.execute)
    /// Modify: read & execute, write and delete.
    static let modifyRights: ACLEntrySpec.Rights = readAndExecuteRights.union(.write).union(.delete)

    public init(_ rights: ACLEntrySpec.Rights) {
        if rights.isSuperset(of: .fullControl) {
            self = .fullControl
        } else if rights == Self.modifyRights || rights == Self.modifyRights.union(.deleteChild) {
            self = .modify
        } else if rights == Self.readAndExecuteRights {
            self = .readAndExecute
        } else if rights == .read {
            self = .read
        } else if rights == .write || rights == ACLEntrySpec.Rights.write.union(.readSecurity) {
            self = .write
        } else {
            self = .special
        }
    }

    /// "Full control" / „Vollzugriff“ …
    public var localizedTitle: String {
        switch self {
        case .fullControl: loc("permissions.access.fullControl")
        case .modify: loc("permissions.access.modify")
        case .readAndExecute: loc("permissions.access.readAndExecute")
        case .read: loc("permissions.access.read")
        case .write: loc("permissions.access.write")
        case .special: loc("permissions.access.special")
        }
    }
}

/// One entry of an item's ACL as the Advanced Security list shows it.
public struct ACLEntryInfo: Hashable, Sendable {
    public var entry: ACLEntrySpec
    /// For inherited entries: the enclosing folder where the entry is defined ("Inherited
    /// from"), `nil` when it cannot be found (for example when the folder was moved or is not
    /// readable).
    public var inheritedFrom: URL?

    public init(entry: ACLEntrySpec, inheritedFrom: URL?) {
        self.entry = entry
        self.inheritedFrom = inheritedFrom
    }
}

/// Reads the ACL entries of an item for the Security tab and the Advanced Security sheet.
public enum AccessControlReader {
    /// The entries of `item` with the folder each inherited entry comes from (PANE-123). The
    /// blocking reads run on a private serial queue.
    public static func entries(of item: URL) async throws -> [ACLEntryInfo] {
        let io = WriterIOQueue(label: "permissions.read", policy: .doNotMaterialize)
        return try await io.run { try entriesNow(of: item) }
    }

    /// The same, synchronously on the caller's queue.
    static func entriesNow(of item: URL) throws(ExplorerError) -> [ACLEntryInfo] {
        try AccessControlList.entries(of: item).map { entry in
            ACLEntryInfo(entry: entry, inheritedFrom: entry.inheritance.contains(.inherited) ? origin(of: entry, above: item) : nil)
        }
    }

    /// The nearest enclosing folder with an explicit (not inherited), inheritable entry of the
    /// same kind, principal and rights.
    static func origin(of entry: ACLEntrySpec, above item: URL) -> URL? {
        var folder = item.standardizedFileURL
        while folder.path != "/" {
            folder = folder.deletingLastPathComponent()
            guard let entries = try? AccessControlList.entries(of: folder) else { continue }
            let defines = entries.contains { candidate in
                candidate.kind == entry.kind && candidate.principal == entry.principal && candidate.rights == entry.rights
                    && !candidate.inheritance.contains(.inherited)
                    && !candidate.inheritance.isDisjoint(with: [.fileInherit, .directoryInherit])
            }
            if defines { return folder }
        }
        return nil
    }
}
