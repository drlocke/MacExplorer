import ExplorerCore
import Foundation
import simd

/// Reads binary and ASCII STL files. STL stores no unit; as in every slicer, one unit is one
/// millimetre. The stored normals are ignored (many programs write zeros), the renderers compute
/// their own.
enum STLParser {
    private static let headerLength = 84
    private static let recordLength = 50

    static func parse(_ data: Data, limits: ModelLimits = .standard, flag: BlockingWorkQueue.CancellationFlag? = nil) throws -> ModelGeometry {
        try data.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let declared = declaredTriangles(bytes)
            // The size decides, not the first word: many binary files start with "solid", too.
            if let declared, declared > 0, headerLength + declared * recordLength == bytes.count {
                return try parseBinary(raw, count: declared, limits: limits, flag: flag)
            }
            if startsWithSolid(bytes), let geometry = try parseASCII(bytes, limits: limits, flag: flag) {
                return geometry
            }
            guard let declared else { throw startsWithSolid(bytes) ? ModelFileError.empty : ModelFileError.damaged }
            if startsWithSolid(bytes), !bytes.prefix(headerLength).contains(0) { throw ModelFileError.empty }
            guard declared > 0 else { throw ModelFileError.empty }
            // Some programs append data after the last triangle.
            guard headerLength + declared * recordLength <= bytes.count else { throw ModelFileError.damaged }
            return try parseBinary(raw, count: declared, limits: limits, flag: flag)
        }
    }

    private static func declaredTriangles(_ bytes: UnsafeBufferPointer<UInt8>) -> Int? {
        guard bytes.count >= headerLength else { return nil }
        return Int(bytes[80]) | Int(bytes[81]) << 8 | Int(bytes[82]) << 16 | Int(bytes[83]) << 24
    }

    private static func startsWithSolid(_ bytes: UnsafeBufferPointer<UInt8>) -> Bool {
        var scanner = ModelByteScanner(bytes)
        guard let word = scanner.nextToken() else { return false }
        return scanner.token(word, equals: "solid")
    }

    private static func parseBinary(_ raw: UnsafeRawBufferPointer, count: Int, limits: ModelLimits,
                                    flag: BlockingWorkQueue.CancellationFlag?) throws -> ModelGeometry {
        guard count <= limits.triangles else { throw ModelFileError.tooComplex }
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity(count * 3)
        func float(_ offset: Int) -> Float {
            Float(bitPattern: UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
        }
        func vertex(_ offset: Int) -> SIMD3<Float> { SIMD3(float(offset), float(offset + 4), float(offset + 8)) }
        for triangle in 0..<count {
            if triangle & 0x3FFF == 0 { try flag?.check() }
            let start = headerLength + triangle * recordLength + 12
            let a = vertex(start), b = vertex(start + 12), c = vertex(start + 24)
            guard ModelGeometry.isUsable(a), ModelGeometry.isUsable(b), ModelGeometry.isUsable(c) else { continue }
            positions.append(a)
            positions.append(b)
            positions.append(c)
        }
        // Coordinates that are all unusable mean that this is no STL file.
        guard !positions.isEmpty else { throw ModelFileError.damaged }
        return geometry(positions, objects: 1)
    }

    /// `nil` when the text has no facets (a binary file whose header starts with "solid").
    private static func parseASCII(_ bytes: UnsafeBufferPointer<UInt8>, limits: ModelLimits,
                                   flag: BlockingWorkQueue.CancellationFlag?) throws -> ModelGeometry? {
        var scanner = ModelByteScanner(bytes)
        var positions: [SIMD3<Float>] = []
        var facet: [SIMD3<Float>] = []
        facet.reserveCapacity(4)
        var objects = 0
        var solidHasFacets = false
        var isInsideFacet = false
        var tokens = 0
        while let token = scanner.nextToken() {
            tokens += 1
            if tokens & 0xFFFF == 0 { try flag?.check() }
            if scanner.token(token, equals: "vertex") {
                guard let x = scanner.nextNumber(), let y = scanner.nextNumber(), let z = scanner.nextNumber() else { throw ModelFileError.damaged }
                facet.append(SIMD3(Float(x), Float(y), Float(z)))
                guard facet.count <= 3 else { throw ModelFileError.damaged }
            } else if scanner.token(token, equals: "facet") {
                guard !isInsideFacet else { throw ModelFileError.damaged }
                isInsideFacet = true
            } else if scanner.token(token, equals: "endfacet") {
                isInsideFacet = false
                guard facet.count == 3 else { throw ModelFileError.damaged }
                if facet.allSatisfy(ModelGeometry.isUsable) {
                    guard positions.count / 3 < limits.triangles else { throw ModelFileError.tooComplex }
                    positions.append(contentsOf: facet)
                    if !solidHasFacets { objects += 1 }
                    solidHasFacets = true
                }
                facet.removeAll(keepingCapacity: true)
            } else if scanner.token(token, equals: "solid") || scanner.token(token, equals: "endsolid") {
                // The rest of the line is the solid's name.
                scanner.skipLine()
                solidHasFacets = false
            }
        }
        guard !positions.isEmpty else { return nil }
        guard !isInsideFacet, facet.isEmpty else { throw ModelFileError.damaged }
        return geometry(positions, objects: objects)
    }

    private static func geometry(_ positions: [SIMD3<Float>], objects: Int) -> ModelGeometry {
        var geometry = ModelGeometry(positions: positions, indices: Array(0..<UInt32(positions.count)), upAxis: .z,
                                     facts: ModelFacts(millimeters: nil, triangleCount: positions.count / 3, objectCount: objects))
        if let box = geometry.boundingBox() { geometry.facts.millimeters = SIMD3<Double>(box.maximum) - SIMD3<Double>(box.minimum) }
        return geometry
    }
}

/// Reads words and numbers from the bytes of a model file without leaving the buffer.
struct ModelByteScanner {
    private let bytes: UnsafeBufferPointer<UInt8>
    private var position: Int
    private let end: Int

    init(_ bytes: UnsafeBufferPointer<UInt8>) { self.init(bytes, range: 0..<bytes.count) }

    init(_ bytes: UnsafeBufferPointer<UInt8>, range: Range<Int>) {
        self.bytes = bytes
        position = range.lowerBound
        end = range.upperBound
    }

    @inline(__always)
    private static func isSpace(_ byte: UInt8) -> Bool { byte == 0x20 || (byte >= 0x09 && byte <= 0x0D) }

    /// The next run of non-space bytes.
    mutating func nextToken() -> Range<Int>? {
        while position < end, Self.isSpace(bytes[position]) { position += 1 }
        guard position < end else { return nil }
        let start = position
        while position < end, !Self.isSpace(bytes[position]) { position += 1 }
        return start..<position
    }

    mutating func skipLine() {
        while position < end, bytes[position] != 0x0A, bytes[position] != 0x0D { position += 1 }
    }

    /// Whether a token is an ASCII word, ignoring case.
    func token(_ range: Range<Int>, equals word: StaticString) -> Bool {
        guard range.count == word.utf8CodeUnitCount else { return false }
        for offset in 0..<range.count where bytes[range.lowerBound + offset] | 0x20 != word.utf8Start[offset] | 0x20 { return false }
        return true
    }

    /// The next token as a finite number, `nil` when there is none or it is no number.
    mutating func nextNumber() -> Double? {
        guard let token = nextToken() else { return nil }
        return Self.number(bytes, token)
    }

    /// Parses `[+-]digits[.digits][e[+-]digits]`, independent of the locale. The result is exact
    /// enough for the single precision that model files need.
    static func number(_ bytes: UnsafeBufferPointer<UInt8>, _ range: Range<Int>) -> Double? {
        var index = range.lowerBound
        let end = range.upperBound
        var isNegative = false
        if index < end, bytes[index] == 0x2B || bytes[index] == 0x2D {
            isNegative = bytes[index] == 0x2D
            index += 1
        }
        var mantissa: UInt64 = 0
        var exponent = 0
        var hasDigits = false
        var isFraction = false
        while index < end {
            let byte = bytes[index]
            if byte >= 0x30, byte <= 0x39 {
                hasDigits = true
                if mantissa < 100_000_000_000_000_000 {
                    mantissa = mantissa * 10 + UInt64(byte - 0x30)
                    if isFraction { exponent -= 1 }
                } else if !isFraction {
                    exponent += 1
                }
            } else if byte == 0x2E, !isFraction {
                isFraction = true
            } else {
                break
            }
            index += 1
        }
        guard hasDigits else { return nil }
        if index < end {
            guard bytes[index] | 0x20 == 0x65 else { return nil }
            index += 1
            var isExponentNegative = false
            if index < end, bytes[index] == 0x2B || bytes[index] == 0x2D {
                isExponentNegative = bytes[index] == 0x2D
                index += 1
            }
            guard index < end else { return nil }
            var value = 0
            while index < end {
                guard bytes[index] >= 0x30, bytes[index] <= 0x39 else { return nil }
                value = min(value * 10 + Int(bytes[index] - 0x30), 10_000)
                index += 1
            }
            exponent += isExponentNegative ? -value : value
        }
        var result = Double(mantissa)
        if mantissa != 0, exponent != 0 { result = scaled(result, exponent) }
        guard result.isFinite else { return nil }
        return isNegative ? -result : result
    }

    private static let powers: [Double] = [1, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13, 1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22]

    private static func scaled(_ value: Double, _ exponent: Int) -> Double {
        if exponent < 0 { return -exponent < powers.count ? value / powers[-exponent] : value * pow(10, Double(exponent)) }
        return exponent < powers.count ? value * powers[exponent] : value * pow(10, Double(exponent))
    }
}
