import Foundation

/// The identity of a display arrangement (TABS-G3): the SHA-256 (hex) of the sorted
/// (display UUID, frame size in points, origin relative to the primary screen, backing scale)
/// of all screens. Window frames are remembered per signature, so undocking restores the laptop
/// frame and re-docking the 5K frame.
///
/// ExplorerCore has no CryptoKit dependency; the digest is computed by a small SHA-256
/// implementation (FIPS 180-4) that is tested against the standard vectors.
public struct ConfigSignature: Hashable, Codable, Sendable, CustomStringConvertible {
    /// The hex digest.
    public let rawValue: String
    /// The sorted display UUIDs: arrangements with the same displays at other resolutions share
    /// it (the second lookup step of TABS-G3).
    public let displaySet: [String]

    /// A stored signature.
    public init(rawValue: String, displaySet: [String]) {
        self.rawValue = rawValue
        self.displaySet = displaySet
    }

    /// The signature of the current arrangement.
    public init(screens: [WindowPlacer.ScreenSnapshot]) {
        let primary = WindowPlacer.primaryScreen(in: screens)
        let originX = primary?.frame.minX ?? 0
        let originY = primary?.frame.minY ?? 0
        func number(_ value: Double) -> String {
            let rounded = (value * 1000).rounded() / 1000
            return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        }
        let lines = screens
            .map { screen in
                [
                    screen.uuid,
                    number(screen.frame.width) + "x" + number(screen.frame.height),
                    number(screen.frame.minX - originX) + "," + number(screen.frame.minY - originY),
                    number(screen.backingScale),
                ].joined(separator: "|")
            }
            .sorted()
        rawValue = Self.sha256Hex(Data(lines.joined(separator: "\n").utf8))
        displaySet = screens.map(\.uuid).sorted()
    }

    public var description: String { rawValue }

    /// Whether the arrangement uses the same displays (possibly at another resolution).
    public func hasSameDisplays(as other: ConfigSignature) -> Bool { displaySet == other.displaySet }

    // MARK: SHA-256

    private static let roundConstants: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    /// The SHA-256 digest of `data` as lowercase hex.
    public static func sha256Hex(_ data: Data) -> String {
        var hash: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) &* 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) { message.append(UInt8(truncatingIfNeeded: bitLength >> UInt64(shift))) }

        func rotateRight(_ value: UInt32, _ count: UInt32) -> UInt32 { (value >> count) | (value << (32 - count)) }
        var words = [UInt32](repeating: 0, count: 64)
        for chunk in stride(from: 0, to: message.count, by: 64) {
            for i in 0..<16 {
                let base = chunk + i * 4
                words[i] = UInt32(message[base]) << 24 | UInt32(message[base + 1]) << 16 | UInt32(message[base + 2]) << 8 | UInt32(message[base + 3])
            }
            for i in 16..<64 {
                let s0 = rotateRight(words[i - 15], 7) ^ rotateRight(words[i - 15], 18) ^ (words[i - 15] >> 3)
                let s1 = rotateRight(words[i - 2], 17) ^ rotateRight(words[i - 2], 19) ^ (words[i - 2] >> 10)
                words[i] = words[i - 16] &+ s0 &+ words[i - 7] &+ s1
            }
            var a = hash[0], b = hash[1], c = hash[2], d = hash[3], e = hash[4], f = hash[5], g = hash[6], h = hash[7]
            for i in 0..<64 {
                let sum1 = rotateRight(e, 6) ^ rotateRight(e, 11) ^ rotateRight(e, 25)
                let choose = (e & f) ^ (~e & g)
                let temp1 = h &+ sum1 &+ choose &+ roundConstants[i] &+ words[i]
                let sum0 = rotateRight(a, 2) ^ rotateRight(a, 13) ^ rotateRight(a, 22)
                let majority = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = sum0 &+ majority
                h = g; g = f; f = e; e = d &+ temp1
                d = c; c = b; b = a; a = temp1 &+ temp2
            }
            hash[0] = hash[0] &+ a; hash[1] = hash[1] &+ b; hash[2] = hash[2] &+ c; hash[3] = hash[3] &+ d
            hash[4] = hash[4] &+ e; hash[5] = hash[5] &+ f; hash[6] = hash[6] &+ g; hash[7] = hash[7] &+ h
        }
        return hash.map { word in
            let hex = String(word, radix: 16)
            return String(repeating: "0", count: 8 - hex.count) + hex
        }.joined()
    }
}
