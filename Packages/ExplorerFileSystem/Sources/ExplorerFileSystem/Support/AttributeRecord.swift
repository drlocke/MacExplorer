import Darwin
import ExplorerCore
import Foundation

/// The T0 attributes of one item as returned by `getattrlist(2)` / `getattrlistbulk(2)`
/// (VIEWS-G271: name, object type, data and allocated size, dates, flags, file ID, mode,
/// uid/gid, link count, FinderInfo and the effective access of the current user).
struct AttributeRecord: Sendable, Hashable {
    /// The object types of `fsobj_type_t`.
    enum ObjectType: UInt32, Sendable {
        case none = 0, regular = 1, directory = 2, block = 3, character = 4, symbolicLink = 5, socket = 6, fifo = 7, bad = 8
    }

    var name: String
    /// A per-entry error (`ATTR_CMN_ERROR`), 0 when the attributes are valid.
    var error: Int32 = 0
    var objectType: ObjectType = .none
    var deviceID: Int32?
    var creationDate: Date?
    var modificationDate: Date?
    var attributeModificationDate: Date?
    var accessDate: Date?
    var addedDate: Date?
    var finderInfo: FinderInfo?
    var ownerID: UInt32?
    var groupID: UInt32?
    /// The mode bits including the file type (`ATTR_CMN_ACCESSMASK`).
    var mode: UInt32?
    /// BSD flags (`st_flags`).
    var flags: UInt32 = 0
    /// Effective access of the calling user: `R_OK`, `W_OK`, `X_OK` bits (`ATTR_CMN_USERACCESS`).
    var userAccess: UInt32?
    var fileID: UInt64?
    var linkCount: UInt32?
    var totalSize: Int64?
    var allocatedSize: Int64?
    var isMountPoint = false
    /// The bytes that deleting the file would free (`ATTR_CMNEXT_PRIVATESIZE`), only in
    /// ``AttributeList/storageRequest()``; smaller than ``allocatedSize`` for APFS clones.
    var privateSize: Int64?
    /// The extended flags (`ATTR_CMNEXT_EXT_FLAGS`), only in ``AttributeList/storageRequest()``.
    var extendedFlags: UInt64 = 0

    /// Whether the file may share blocks with a clone or a snapshot (`EF_MAY_SHARE_BLOCKS`).
    var mayShareBlocks: Bool { extendedFlags & UInt64(EF_MAY_SHARE_BLOCKS) != 0 }
    var isDirectory: Bool { objectType == .directory }
    var isSymbolicLink: Bool { objectType == .symbolicLink }
    var isDataless: Bool { flags & FileFlags.systemDataless != 0 }

    /// Whether the current user may read / write / search (`nil` when unknown).
    var canRead: Bool? { userAccess.map { $0 & UInt32(R_OK) != 0 } }
    var canWrite: Bool? { userAccess.map { $0 & UInt32(W_OK) != 0 } }
    var canExecute: Bool? { userAccess.map { $0 & UInt32(X_OK) != 0 } }

    /// A record from `lstat` (fallback when `getattrlistbulk` is not supported).
    init(name: String, stat info: stat, userAccess: UInt32? = nil) {
        self.name = name
        switch info.st_mode & S_IFMT {
        case S_IFDIR: objectType = .directory
        case S_IFLNK: objectType = .symbolicLink
        case S_IFREG: objectType = .regular
        case S_IFBLK: objectType = .block
        case S_IFCHR: objectType = .character
        case S_IFSOCK: objectType = .socket
        case S_IFIFO: objectType = .fifo
        default: objectType = .none
        }
        deviceID = info.st_dev
        creationDate = POSIX.date(info.st_birthtimespec)
        modificationDate = POSIX.date(info.st_mtimespec)
        attributeModificationDate = POSIX.date(info.st_ctimespec)
        accessDate = POSIX.date(info.st_atimespec)
        ownerID = info.st_uid
        groupID = info.st_gid
        mode = UInt32(info.st_mode)
        flags = info.st_flags
        self.userAccess = userAccess
        fileID = info.st_ino
        linkCount = UInt32(info.st_nlink)
        if objectType != .directory {
            totalSize = info.st_size
            allocatedSize = info.st_blocks * 512
        }
    }

    init(name: String) {
        self.name = name
    }
}

/// Builds `attrlist` requests and parses the packed buffers of `getattrlist(2)` and
/// `getattrlistbulk(2)`.
///
/// Attributes appear in the buffer in bit order of their group (common, volume, directory,
/// file, fork), each aligned to four bytes; only those present in the returned
/// `attribute_set_t` are packed. Parsing is driven by that returned set, so file systems that
/// do not support an attribute are handled without `FSOPT_PACK_INVAL_ATTRS`.
enum AttributeList {
    /// The T0 request of a listing (VIEWS-G271). Deliberately without `ATTR_DIR_ENTRYCOUNT`
    /// (T3) and security descriptors (T2), which cost extra round trips on SMB.
    static func listingRequest(bulk: Bool) -> attrlist {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        var common = attrgroup_t(
            ATTR_CMN_NAME | ATTR_CMN_DEVID | ATTR_CMN_OBJTYPE | ATTR_CMN_CRTIME | ATTR_CMN_MODTIME | ATTR_CMN_CHGTIME
                | ATTR_CMN_ACCTIME | ATTR_CMN_FNDRINFO | ATTR_CMN_OWNERID | ATTR_CMN_GRPID | ATTR_CMN_ACCESSMASK
                | ATTR_CMN_FLAGS | ATTR_CMN_USERACCESS | ATTR_CMN_FILEID | ATTR_CMN_ADDEDTIME
        ) | ATTR_CMN_RETURNED_ATTRS
        if bulk { common |= attrgroup_t(ATTR_CMN_ERROR) }
        list.commonattr = common
        list.dirattr = attrgroup_t(ATTR_DIR_LINKCOUNT | ATTR_DIR_MOUNTSTATUS)
        list.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT | ATTR_FILE_TOTALSIZE | ATTR_FILE_ALLOCSIZE)
        return list
    }

    /// The request of the folder size walker (PANE-135): type, sizes, IDs, link count, flags
    /// and FinderInfo (package detection).
    static func sizeRequest() -> attrlist {
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(
            ATTR_CMN_NAME | ATTR_CMN_DEVID | ATTR_CMN_OBJTYPE | ATTR_CMN_FNDRINFO | ATTR_CMN_FLAGS | ATTR_CMN_FILEID
                | ATTR_CMN_ERROR
        ) | ATTR_CMN_RETURNED_ATTRS
        list.dirattr = attrgroup_t(ATTR_DIR_MOUNTSTATUS)
        list.fileattr = attrgroup_t(ATTR_FILE_LINKCOUNT | ATTR_FILE_TOTALSIZE | ATTR_FILE_ALLOCSIZE)
        return list
    }

    /// The request of the disk space analysis: ``sizeRequest()`` plus the private size and the
    /// extended flags. The call needs `FSOPT_ATTR_CMN_EXTENDED`; file systems without these
    /// attributes leave them out of the returned set or refuse the request.
    static func storageRequest() -> attrlist {
        var list = sizeRequest()
        list.commonattr |= attrgroup_t(ATTR_CMN_MODTIME)
        list.forkattr = attrgroup_t(ATTR_CMNEXT_PRIVATESIZE | ATTR_CMNEXT_EXT_FLAGS)
        return list
    }

    /// Reads the T0 attributes of one item (`getattrlist`, `FSOPT_NOFOLLOW`).
    static func record(atPath path: String) throws(ExplorerError) -> AttributeRecord {
        var list = listingRequest(bulk: false)
        let size = 4 * 1024
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 8)
        defer { buffer.deallocate() }
        guard getattrlist(path, &list, buffer, size, UInt32(FSOPT_NOFOLLOW)) == 0 else {
            throw POSIX.error(path: path)
        }
        let length = Int(buffer.loadUnaligned(as: UInt32.self))
        var record = parse(entry: UnsafeRawBufferPointer(start: buffer, count: min(length, size)), fallbackName: POSIX.lastComponent(path))
        if record.name.isEmpty || path == "/" { record.name = POSIX.lastComponent(path) }
        return record
    }

    /// Parses one packed entry (starting with its `u_int32_t` length).
    static func parse(entry: UnsafeRawBufferPointer, fallbackName: String = "") -> AttributeRecord {
        var reader = Reader(buffer: entry, offset: 4)
        var record = AttributeRecord(name: fallbackName)
        guard let returned = reader.attributeSet() else { return record }
        let common = returned.commonattr
        func has(_ bit: Int32) -> Bool { common & attrgroup_t(bit) != 0 }

        if has(ATTR_CMN_ERROR) { record.error = Int32(bitPattern: reader.uint32() ?? 0) }
        if has(ATTR_CMN_NAME), let name = reader.reference() {
            record.name = name.isEmpty ? fallbackName : name
        }
        if has(ATTR_CMN_DEVID) { record.deviceID = reader.uint32().map { Int32(bitPattern: $0) } }
        if has(ATTR_CMN_FSID) { reader.skip(8) }
        if has(ATTR_CMN_OBJTYPE) { record.objectType = reader.uint32().flatMap(AttributeRecord.ObjectType.init(rawValue:)) ?? .none }
        if has(ATTR_CMN_OBJTAG) { reader.skip(4) }
        if has(ATTR_CMN_OBJID) { reader.skip(8) }
        if has(ATTR_CMN_OBJPERMANENTID) { reader.skip(8) }
        if has(ATTR_CMN_PAROBJID) { reader.skip(8) }
        if has(ATTR_CMN_SCRIPT) { reader.skip(4) }
        if has(ATTR_CMN_CRTIME) { record.creationDate = reader.timespec() }
        if has(ATTR_CMN_MODTIME) { record.modificationDate = reader.timespec() }
        if has(ATTR_CMN_CHGTIME) { record.attributeModificationDate = reader.timespec() }
        if has(ATTR_CMN_ACCTIME) { record.accessDate = reader.timespec() }
        if has(ATTR_CMN_BKUPTIME) { reader.skip(16) }
        if has(ATTR_CMN_FNDRINFO) { record.finderInfo = reader.bytes(32).map(FinderInfo.init(bytes:)) }
        if has(ATTR_CMN_OWNERID) { record.ownerID = reader.uint32() }
        if has(ATTR_CMN_GRPID) { record.groupID = reader.uint32() }
        if has(ATTR_CMN_ACCESSMASK) { record.mode = reader.uint32() }
        if has(ATTR_CMN_FLAGS) { record.flags = reader.uint32() ?? 0 }
        if has(ATTR_CMN_GEN_COUNT) { reader.skip(4) }
        if has(ATTR_CMN_DOCUMENT_ID) { reader.skip(4) }
        if has(ATTR_CMN_USERACCESS) { record.userAccess = reader.uint32() }
        if has(ATTR_CMN_EXTENDED_SECURITY) { reader.skip(8) }
        if has(ATTR_CMN_UUID) { reader.skip(16) }
        if has(ATTR_CMN_GRPUUID) { reader.skip(16) }
        if has(ATTR_CMN_FILEID) { record.fileID = reader.uint64() }
        if has(ATTR_CMN_PARENTID) { reader.skip(8) }
        if has(ATTR_CMN_FULLPATH) { reader.skip(8) }
        if has(ATTR_CMN_ADDEDTIME) { record.addedDate = reader.timespec() }
        if has(ATTR_CMN_DATA_PROTECT_FLAGS) { reader.skip(4) }

        let directory = returned.dirattr
        if directory & attrgroup_t(ATTR_DIR_LINKCOUNT) != 0 { record.linkCount = reader.uint32() }
        if directory & attrgroup_t(ATTR_DIR_ENTRYCOUNT) != 0 { reader.skip(4) }
        if directory & attrgroup_t(ATTR_DIR_MOUNTSTATUS) != 0 {
            record.isMountPoint = (reader.uint32() ?? 0) & UInt32(DIR_MNTSTATUS_MNTPOINT) != 0
        }

        let file = returned.fileattr
        if file & attrgroup_t(ATTR_FILE_LINKCOUNT) != 0 { record.linkCount = reader.uint32() }
        if file & attrgroup_t(ATTR_FILE_TOTALSIZE) != 0 { record.totalSize = reader.int64() }
        if file & attrgroup_t(ATTR_FILE_ALLOCSIZE) != 0 { record.allocatedSize = reader.int64() }

        // Only requests with `FSOPT_ATTR_CMN_EXTENDED` set these bits.
        let extended = returned.forkattr
        if extended & attrgroup_t(ATTR_CMNEXT_PRIVATESIZE) != 0 { record.privateSize = reader.int64() }
        if extended & attrgroup_t(ATTR_CMNEXT_EXT_FLAGS) != 0 { record.extendedFlags = reader.uint64() ?? 0 }
        return record
    }

    /// Bounds-checked little-endian reads from a packed attribute buffer.
    struct Reader {
        let buffer: UnsafeRawBufferPointer
        var offset: Int

        mutating func skip(_ count: Int) { offset += count }

        mutating func uint32() -> UInt32? {
            guard offset + 4 <= buffer.count, let base = buffer.baseAddress else { return nil }
            defer { offset += 4 }
            return base.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }

        mutating func uint64() -> UInt64? {
            guard offset + 8 <= buffer.count, let base = buffer.baseAddress else { return nil }
            defer { offset += 8 }
            return base.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
        }

        mutating func int64() -> Int64? { uint64().map { Int64(bitPattern: $0) } }

        mutating func timespec() -> Date? {
            guard offset + 16 <= buffer.count, let base = buffer.baseAddress else { return nil }
            defer { offset += 16 }
            let seconds = base.loadUnaligned(fromByteOffset: offset, as: Int.self)
            let nanoseconds = base.loadUnaligned(fromByteOffset: offset + 8, as: Int.self)
            return POSIX.date(Darwin.timespec(tv_sec: seconds, tv_nsec: nanoseconds))
        }

        mutating func bytes(_ count: Int) -> [UInt8]? {
            guard offset + count <= buffer.count else { return nil }
            defer { offset += count }
            return Array(buffer[offset..<(offset + count)])
        }

        mutating func attributeSet() -> attribute_set_t? {
            let size = MemoryLayout<attribute_set_t>.size
            guard offset + size <= buffer.count, let base = buffer.baseAddress else { return nil }
            defer { offset += size }
            return base.loadUnaligned(fromByteOffset: offset, as: attribute_set_t.self)
        }

        /// An `attrreference_t` pointing to a NUL-terminated UTF-8 string.
        mutating func reference() -> String? {
            let start = offset
            guard let rawOffset = uint32(), let length = uint32(), let base = buffer.baseAddress else { return nil }
            let dataOffset = start + Int(Int32(bitPattern: rawOffset))
            let byteCount = Int(length)
            guard dataOffset >= 0, byteCount > 0, dataOffset + byteCount <= buffer.count else { return nil }
            let bytes = UnsafeRawBufferPointer(start: base + dataOffset, count: byteCount - 1)
            return String(decoding: bytes, as: UTF8.self)
        }
    }
}

/// The 32 bytes of `com.apple.FinderInfo` (FileInfo + ExtendedFileInfo, or FolderInfo +
/// ExtendedFolderInfo), all big-endian.
public struct FinderInfo: Sendable, Hashable {
    /// The raw bytes (zero-padded to 32).
    public let bytes: [UInt8]

    /// Creates the value from raw bytes; shorter input is zero-padded.
    public init(bytes: [UInt8]) {
        self.bytes = Array((bytes + [UInt8](repeating: 0, count: 32)).prefix(32))
    }

    private func uint16(at offset: Int) -> UInt16 { UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1]) }
    private func uint32(at offset: Int) -> UInt32 {
        UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16 | UInt32(bytes[offset + 2]) << 8 | UInt32(bytes[offset + 3])
    }

    /// The four-character file type (files only).
    public var fileType: UInt32 { uint32(at: 0) }
    /// The four-character creator (files only).
    public var creator: UInt32 { uint32(at: 4) }
    /// The Finder flags.
    public var finderFlags: UInt16 { uint16(at: 8) }
    /// The extended Finder flags (bytes 24–25).
    public var extendedFlags: UInt16 { uint16(at: 24) }

    /// `kIsAlias`: the file is a Finder alias.
    public var isAlias: Bool { finderFlags & 0x8000 != 0 }
    /// `kIsInvisible`.
    public var isInvisible: Bool { finderFlags & 0x4000 != 0 }
    /// `kHasBundle`: the folder is a package.
    public var hasBundle: Bool { finderFlags & 0x2000 != 0 }
    /// `kHasCustomIcon`.
    public var hasCustomIcon: Bool { finderFlags & 0x0400 != 0 }
    /// The hidden-extension bit (`hasHiddenExtension`).
    public var hasHiddenExtension: Bool { finderFlags & 0x0010 != 0 }
    /// The legacy color label 0–7 (bits 1–3 of the Finder flags).
    public var colorLabel: Int { Int((finderFlags >> 1) & 0x7) }

    /// `kExtendedFlagsAreInvalid`: the extended flags carry no meaning.
    public var extendedFlagsAreInvalid: Bool { extendedFlags & 0x8000 != 0 }
    /// `kExtendedFlagObjectIsBusy` (OPS-G013).
    public var hasBusyFlag: Bool { !extendedFlagsAreInvalid && extendedFlags & 0x0080 != 0 }

    /// A four-character code from its string ("bzy ").
    public static func fourCharacterCode(_ text: String) -> UInt32 {
        text.utf8.prefix(4).reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
    }
}
