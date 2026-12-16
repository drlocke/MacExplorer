import ExplorerCore
import Foundation
import zlib

// Raw deflate and inflate (RFC 1951, windowBits −15) on the system zlib for MacExplorer's own ZIP
// writer (DEV-086, DEV-092; open issue 2 of the devices area: the Compression framework has no
// level control, zlib is a system library allowed by D-31).

/// A raw-deflate compressor with a level from 1 (fastest) to 9 (smallest).
final class ZipDeflater {
    private let stream: UnsafeMutablePointer<z_stream>
    private var output = [UInt8](repeating: 0, count: 256 * 1024)

    init(level: Int) throws {
        stream = .allocate(capacity: 1)
        stream.initialize(to: z_stream())
        let status = deflateInit2_(stream, Int32(min(max(level, 1), 9)), Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY,
                                   ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else {
            stream.deinitialize(count: 1)
            stream.deallocate()
            throw ExplorerError(.underlying, domain: "zlib", code: Int(status), underlyingDescription: "deflateInit2 failed")
        }
    }

    deinit {
        deflateEnd(stream)
        stream.deinitialize(count: 1)
        stream.deallocate()
    }

    /// Compresses `input`; with `finish` the stream is completed. Compressed bytes are handed to
    /// `sink` in chunks.
    func process(_ input: UnsafeRawBufferPointer, finish: Bool, sink: (UnsafeRawBufferPointer) throws -> Void) throws {
        stream.pointee.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
        stream.pointee.avail_in = uInt(input.count)
        let flush = finish ? Z_FINISH : Z_NO_FLUSH
        let stream = stream
        try output.withUnsafeMutableBytes { buffer in
            let base = buffer.bindMemory(to: Bytef.self).baseAddress
            while true {
                stream.pointee.next_out = base
                stream.pointee.avail_out = uInt(buffer.count)
                let status = deflate(stream, flush)
                guard status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR else {
                    throw ExplorerError(.writeFailed, domain: "zlib", code: Int(status), underlyingDescription: "deflate failed")
                }
                let produced = buffer.count - Int(stream.pointee.avail_out)
                if produced > 0 { try sink(UnsafeRawBufferPointer(rebasing: UnsafeRawBufferPointer(buffer)[0..<produced])) }
                if status == Z_STREAM_END || status == Z_BUF_ERROR { break }
                // Without finishing, deflate consumed all input once the output buffer has room left.
                if !finish, stream.pointee.avail_out != 0 { break }
            }
        }
    }

    /// Compresses a whole buffer in one call.
    static func compress(_ data: Data, level: Int) throws -> Data {
        let deflater = try ZipDeflater(level: level)
        var result = Data()
        try data.withUnsafeBytes { input in
            try deflater.process(input, finish: true) { chunk in result.append(contentsOf: chunk) }
        }
        return result
    }
}

/// A raw-inflate decompressor (reading entries of documents MacExplorer rewrites, OOXML).
final class ZipInflater {
    private let stream: UnsafeMutablePointer<z_stream>
    private var output = [UInt8](repeating: 0, count: 256 * 1024)
    private(set) var isFinished = false

    init() throws {
        stream = .allocate(capacity: 1)
        stream.initialize(to: z_stream())
        let status = inflateInit2_(stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size))
        guard status == Z_OK else {
            stream.deinitialize(count: 1)
            stream.deallocate()
            throw ExplorerError(.underlying, domain: "zlib", code: Int(status), underlyingDescription: "inflateInit2 failed")
        }
    }

    deinit {
        inflateEnd(stream)
        stream.deinitialize(count: 1)
        stream.deallocate()
    }

    /// Decompresses `input`, handing the output to `sink`. Throws `archiveError(.corrupt)` for
    /// invalid data.
    func process(_ input: UnsafeRawBufferPointer, sink: (UnsafeRawBufferPointer) throws -> Void) throws {
        guard !isFinished, !input.isEmpty else { return }
        stream.pointee.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: Bytef.self).baseAddress)
        stream.pointee.avail_in = uInt(input.count)
        let stream = stream
        var finished = false
        try output.withUnsafeMutableBytes { buffer in
            let base = buffer.bindMemory(to: Bytef.self).baseAddress
            while true {
                stream.pointee.next_out = base
                stream.pointee.avail_out = uInt(buffer.count)
                let status = inflate(stream, Z_NO_FLUSH)
                guard status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR else {
                    throw ExplorerError(.archiveError(.corrupt), domain: "zlib", code: Int(status), underlyingDescription: "inflate failed")
                }
                let produced = buffer.count - Int(stream.pointee.avail_out)
                if produced > 0 { try sink(UnsafeRawBufferPointer(rebasing: UnsafeRawBufferPointer(buffer)[0..<produced])) }
                if status == Z_STREAM_END {
                    finished = true
                    break
                }
                if status == Z_BUF_ERROR || (stream.pointee.avail_in == 0 && stream.pointee.avail_out != 0) { break }
            }
        }
        if finished { isFinished = true }
    }

    /// Decompresses a whole buffer; `limit` bounds the output (zip-bomb protection).
    static func decompress(_ data: Data, limit: Int) throws -> Data {
        let inflater = try ZipInflater()
        var result = Data()
        try data.withUnsafeBytes { input in
            try inflater.process(input) { chunk in
                guard result.count + chunk.count <= limit else { throw ExplorerError(.archiveError(.tooLarge)) }
                result.append(contentsOf: chunk)
            }
        }
        guard inflater.isFinished else { throw ExplorerError(.archiveError(.corrupt), underlyingDescription: "truncated deflate stream") }
        return result
    }
}

/// The ZIP CRC-32 through zlib's optimized implementation (same polynomial as `ZipFormat.CRC32`).
struct ZipChecksum {
    private(set) var value: UInt32 = 0

    mutating func update(_ bytes: UnsafeRawBufferPointer) {
        guard !bytes.isEmpty, let base = bytes.bindMemory(to: Bytef.self).baseAddress else { return }
        var remaining = bytes.count
        var pointer = base
        var crc = uLong(value)
        while remaining > 0 {
            let chunk = min(remaining, Int(Int32.max))
            crc = crc32(crc, pointer, uInt(chunk))
            pointer += chunk
            remaining -= chunk
        }
        value = UInt32(truncatingIfNeeded: crc)
    }

    mutating func update(_ data: Data) {
        data.withUnsafeBytes { update($0) }
    }

    static func checksum(_ data: Data) -> UInt32 {
        var checksum = ZipChecksum()
        checksum.update(data)
        return checksum.value
    }
}
