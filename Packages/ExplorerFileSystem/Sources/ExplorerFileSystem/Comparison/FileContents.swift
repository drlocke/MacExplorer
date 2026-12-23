import Darwin
import ExplorerCore
import Foundation

/// Two reusable read buffers.
final class ComparisonBuffers {
    static let size = 1 << 20
    let left = UnsafeMutableRawBufferPointer.allocate(byteCount: size, alignment: 16)
    let right = UnsafeMutableRawBufferPointer.allocate(byteCount: size, alignment: 16)

    deinit {
        left.deallocate()
        right.deallocate()
    }
}

/// An open file of a comparison.
private struct ComparedFile: ~Copyable {
    let descriptor: Int32
    let info: stat
    let path: String

    init(path: String) throws(ExplorerError) {
        // O_NONBLOCK keeps a pipe that replaced the file from blocking the open.
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw POSIX.error(path: path) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            let code = errno
            close(descriptor)
            throw POSIX.error(path: path, code: code)
        }
        guard info.st_mode & S_IFMT == S_IFREG else {
            close(descriptor)
            throw POSIX.error(path: path, code: EINVAL)
        }
        self.descriptor = descriptor
        self.info = info
        self.path = path
    }

    /// Fills the buffer; fewer bytes mean the end of the file.
    func read(into buffer: UnsafeMutableRawBufferPointer) throws(ExplorerError) -> Int {
        var filled = 0
        while filled < buffer.count {
            let count = Darwin.read(descriptor, buffer.baseAddress! + filled, buffer.count - filled)
            if count == 0 { break }
            if count < 0 {
                if errno == EINTR { continue }
                throw POSIX.error(path: path)
            }
            filled += count
        }
        return filled
    }

    deinit { close(descriptor) }
}

/// Compares the contents of files (CMP-005, CMP-010).
public enum FileContents {
    /// Whether two files have the same contents; `nil` when it was cancelled.
    static func compare(_ left: String, _ right: String, buffers: ComparisonBuffers, cancelled: CancellationFlag) -> ComparisonVerdict? {
        do throws(ExplorerError) {
            let l = try ComparedFile(path: left)
            let r = try ComparedFile(path: right)
            if l.info.st_dev == r.info.st_dev, l.info.st_ino == r.info.st_ino { return .equal }
            if l.info.st_size != r.info.st_size { return .different }
            while true {
                if cancelled.isCancelled { return nil }
                let leftCount = try l.read(into: buffers.left)
                let rightCount = try r.read(into: buffers.right)
                guard leftCount == rightCount, memcmp(buffers.left.baseAddress!, buffers.right.baseAddress!, leftCount) == 0 else { return .different }
                if leftCount < ComparisonBuffers.size { return .equal }
            }
        } catch {
            return .unreadable
        }
    }

    /// Compares two files byte by byte and lists the first `rowLimit` differing rows (CMP-010).
    /// `progress` receives the bytes compared so far. Cancelling the task stops the work.
    public static func compareBytes(left: URL, right: URL, rowLimit: Int = 1000, policy: DatalessIOPolicy = .doNotMaterialize,
                                    progress: @escaping @Sendable (Int64) -> Void = { _ in }) async throws -> ByteComparison {
        let cancelled = CancellationFlag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ByteComparison, any Error>) in
                DispatchQueue(label: "de.macexplorer.fs.byteComparison", qos: .userInitiated).async {
                    continuation.resume(with: Result {
                        try withIOPolicy(policy) {
                            try bytes(left: POSIX.path(left), right: POSIX.path(right), rowLimit: rowLimit, cancelled: cancelled, progress: progress)
                        }
                    })
                }
            }
        } onCancel: {
            cancelled.cancel()
        }
    }

    private static func bytes(left: String, right: String, rowLimit: Int, cancelled: CancellationFlag, progress: (Int64) -> Void) throws -> ByteComparison {
        let l = try ComparedFile(path: left)
        let r = try ComparedFile(path: right)
        let buffers = ComparisonBuffers()
        let width = ByteComparison.bytesPerRow
        var result = ByteComparison(leftSize: Int64(l.info.st_size), rightSize: Int64(r.info.st_size))
        var offset: Int64 = 0
        while true {
            if cancelled.isCancelled { throw CancellationError() }
            let leftCount = try l.read(into: buffers.left)
            let rightCount = try r.read(into: buffers.right)
            let common = min(leftCount, rightCount)
            let longest = max(leftCount, rightCount)
            if longest == 0 { break }
            if leftCount != rightCount || memcmp(buffers.left.baseAddress!, buffers.right.baseAddress!, common) != 0 {
                var row = 0
                while row < longest {
                    let leftEnd = min(row + width, leftCount)
                    let rightEnd = min(row + width, rightCount)
                    let commonEnd = min(leftEnd, rightEnd)
                    let sameLength = leftEnd == rightEnd
                    if !sameLength || memcmp(buffers.left.baseAddress! + row, buffers.right.baseAddress! + row, commonEnd - row) != 0 {
                        var first: Int?
                        if row < commonEnd {
                            for index in row ..< commonEnd where buffers.left[index] != buffers.right[index] {
                                result.differingBytes += 1
                                if first == nil { first = index }
                            }
                        }
                        if result.firstDifference == nil { result.firstDifference = offset + Int64(first ?? max(commonEnd, row)) }
                        if result.rows.count < rowLimit {
                            result.rows.append(ByteComparison.Row(offset: offset + Int64(row),
                                                                  left: row < leftEnd ? Array(buffers.left[row ..< leftEnd]) : [],
                                                                  right: row < rightEnd ? Array(buffers.right[row ..< rightEnd]) : []))
                        } else {
                            result.hasMoreRows = true
                        }
                    }
                    row += width
                }
            }
            offset += Int64(longest)
            progress(offset)
            if common < ComparisonBuffers.size {
                // One file ended: the rest of the longer one is additional, nothing more to compare.
                if longest == ComparisonBuffers.size { result.hasMoreRows = true }
                break
            }
        }
        return result
    }
}

/// A file read for a comparison.
public struct ComparedFileContents: Sendable {
    /// The size on disk.
    public var size: Int64
    /// The modification date.
    public var modified: Date
    /// The contents, `nil` when the file is larger than the limit.
    public var data: Data?
    /// The raw `com.apple.TextEncoding` attribute.
    public var encodingAttribute: Data?
}

extension FileContents {
    /// Reads a file of at most `limit` bytes; a larger one reports its size and date only. The user
    /// opened this very file, so a cloud-only file is downloaded.
    public static func load(_ url: URL, limit: Int, policy: DatalessIOPolicy = .materialize) async throws -> ComparedFileContents {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ComparedFileContents, any Error>) in
            DispatchQueue(label: "de.macexplorer.fs.comparisonLoad", qos: .userInitiated).async {
                continuation.resume(with: Result {
                    try withIOPolicy(policy) {
                        let path = POSIX.path(url)
                        let info = try POSIX.lstat(path)
                        guard info.st_mode & S_IFMT == S_IFREG else { throw POSIX.error(path: path, code: EINVAL) }
                        var result = ComparedFileContents(size: Int64(info.st_size), modified: POSIX.date(info.st_mtimespec) ?? .distantPast)
                        guard info.st_size <= limit else { return result }
                        if FileSystemService.refusesContentRead(bsdFlags: info.st_flags, policy: policy) {
                            throw ExplorerError(.notDownloaded, url: url, itemName: FileNameCodec.displayName(of: url))
                        }
                        do {
                            result.data = try Data(contentsOf: url)
                        } catch {
                            throw POSIX.error(path: path, code: ((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError).map { Int32($0.code) } ?? EIO)
                        }
                        result.encodingAttribute = try? ExtendedAttributes.value("com.apple.TextEncoding", atPath: path)
                        return result
                    }
                })
            }
        }
    }

    /// Whether the item is a folder, a file or missing (`nil`); a symbolic link counts as what it is.
    public static func isFolder(_ url: URL) async -> Bool? {
        await withCheckedContinuation { continuation in
            DispatchQueue(label: "de.macexplorer.fs.comparisonLoad", qos: .userInitiated).async {
                let info = try? POSIX.lstat(POSIX.path(url))
                continuation.resume(returning: info.map { $0.st_mode & S_IFMT == S_IFDIR })
            }
        }
    }
}
