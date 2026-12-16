import CommonCrypto
import ExplorerCore
import Foundation

/// The CRC-32 used by ZIP (polynomial 0xEDB88320), byte-wise for the ZipCrypto key schedule and
/// block-wise for entry checks.
enum ZipCRC {
    static let table: [UInt32] = (0..<256).map { index -> UInt32 in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 != 0 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    @inline(__always)
    static func update(_ crc: UInt32, byte: UInt8) -> UInt32 {
        table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
    }

    /// Continues a running CRC (start with `0`, the value is finalized on every call).
    static func update(_ crc: UInt32, data: Data) -> UInt32 {
        var value = crc ^ 0xFFFF_FFFF
        data.withUnsafeBytes { raw in
            for byte in raw.bindMemory(to: UInt8.self) { value = table[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8) }
        }
        return value ^ 0xFFFF_FFFF
    }
}

/// The traditional PKWARE stream cipher ("ZipCrypto", APPNOTE §6.1), implemented here because no
/// system library offers it (DEV-085).
struct ZipCrypto {
    private var key0: UInt32 = 0x1234_5678
    private var key1: UInt32 = 0x2345_6789
    private var key2: UInt32 = 0x3456_7890

    /// The length of the encryption header before the data.
    static let headerLength = 12

    init(password: [UInt8]) {
        for byte in password { update(byte) }
    }

    private mutating func update(_ byte: UInt8) {
        key0 = ZipCRC.update(key0, byte: byte)
        key1 = (key1 &+ (key0 & 0xFF)) &* 134_775_813 &+ 1
        key2 = ZipCRC.update(key2, byte: UInt8(truncatingIfNeeded: key1 >> 24))
    }

    private var streamByte: UInt8 {
        let temp = UInt32(UInt16(truncatingIfNeeded: key2 | 2))
        return UInt8(truncatingIfNeeded: (temp &* (temp ^ 1)) >> 8)
    }

    mutating func decrypt(_ data: Data) -> Data {
        var output = Data(count: data.count)
        output.withUnsafeMutableBytes { target in
            data.withUnsafeBytes { source in
                let input = source.bindMemory(to: UInt8.self)
                let out = target.bindMemory(to: UInt8.self)
                for index in 0..<input.count {
                    let plain = input[index] ^ streamByte
                    update(plain)
                    out[index] = plain
                }
            }
        }
        return output
    }

    mutating func encrypt(_ data: Data) -> Data {
        var output = Data(count: data.count)
        output.withUnsafeMutableBytes { target in
            data.withUnsafeBytes { source in
                let input = source.bindMemory(to: UInt8.self)
                let out = target.bindMemory(to: UInt8.self)
                for index in 0..<input.count {
                    let plain = input[index]
                    out[index] = plain ^ streamByte
                    update(plain)
                }
            }
        }
        return output
    }

    /// Decrypts the 12-byte header and checks its last byte against `checkByte` (the CRC's high
    /// byte, or the DOS time's high byte when a data descriptor follows).
    mutating func verifyHeader(_ header: Data, checkByte: UInt8) -> Bool {
        guard header.count == Self.headerLength else { return false }
        let plain = decrypt(header)
        return plain[plain.startIndex + Self.headerLength - 1] == checkByte
    }
}

/// WinZip AES decryption (AE-1/AE-2): PBKDF2-HMAC-SHA1 with 1 000 iterations, AES-CTR with a
/// little-endian counter starting at 1, HMAC-SHA1 authentication (first 10 bytes) and a 2-byte
/// password verifier (DEV-085). CommonCrypto's CTR mode counts big-endian, so the key stream is
/// produced with AES-ECB over the counter blocks.
final class WinZipAESDecryptor {
    /// The length of the authentication code after the data.
    static let authenticationCodeLength = 10
    static let verifierLength = 2
    static let iterations: UInt32 = 1_000

    private let cryptor: CCCryptorRef
    private var hmac = CCHmacContext()
    private var counter: UInt64 = 1
    private var keyStream = [UInt8](repeating: 0, count: 16)
    private var keyStreamPosition = 16

    /// Derives the keys; returns `nil` when the password verifier does not match (wrong password).
    init?(password passwordBytes: [UInt8], salt: Data, verifier: Data, keyBits: Int) {
        let keyLength = keyBits / 8
        let derivedLength = 2 * keyLength + Self.verifierLength
        var derived = [UInt8](repeating: 0, count: derivedLength)
        let status = salt.withUnsafeBytes { saltBytes in
            passwordBytes.withUnsafeBufferPointer { passwordPointer in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2), passwordPointer.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) },
                    passwordBytes.count, saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), Self.iterations, &derived, derivedLength
                )
            }
        }
        guard status == kCCSuccess, Array(verifier) == Array(derived[(2 * keyLength)..<derivedLength]) else { return nil }
        var reference: CCCryptorRef?
        let created = derived.withUnsafeBufferPointer { keys in
            CCCryptorCreate(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), keys.baseAddress, keyLength, nil, &reference)
        }
        guard created == kCCSuccess, let reference else { return nil }
        cryptor = reference
        derived.withUnsafeBufferPointer { keys in
            if let base = keys.baseAddress { CCHmacInit(&hmac, CCHmacAlgorithm(kCCHmacAlgSHA1), base + keyLength, keyLength) }
        }
    }

    deinit {
        CCCryptorRelease(cryptor)
    }

    /// Decrypts a chunk of ciphertext (and adds it to the authentication code).
    func decrypt(_ data: Data) -> Data {
        data.withUnsafeBytes { raw in CCHmacUpdate(&hmac, raw.baseAddress, raw.count) }
        var output = Data(count: data.count)
        output.withUnsafeMutableBytes { target in
            data.withUnsafeBytes { source in
                let input = source.bindMemory(to: UInt8.self)
                let out = target.bindMemory(to: UInt8.self)
                for index in 0..<input.count {
                    if keyStreamPosition == 16 { refillKeyStream() }
                    out[index] = input[index] ^ keyStream[keyStreamPosition]
                    keyStreamPosition += 1
                }
            }
        }
        return output
    }

    /// Whether the stored authentication code matches the ciphertext.
    func verify(authenticationCode: Data) -> Bool {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        CCHmacFinal(&hmac, &digest)
        return Array(digest.prefix(Self.authenticationCodeLength)) == Array(authenticationCode)
    }

    private func refillKeyStream() {
        var block = [UInt8](repeating: 0, count: 16)
        var value = counter
        for index in 0..<8 {
            block[index] = UInt8(truncatingIfNeeded: value)
            value >>= 8
        }
        counter &+= 1
        var moved = 0
        _ = block.withUnsafeBufferPointer { input in
            keyStream.withUnsafeMutableBufferPointer { output in
                CCCryptorUpdate(cryptor, input.baseAddress, 16, output.baseAddress, 16, &moved)
            }
        }
        keyStreamPosition = 0
    }
}
