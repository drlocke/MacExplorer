import CommonCrypto
import Darwin
import ExplorerCore
import Foundation

// ZIP entry encryption for MacExplorer's own writer (DEV-085, DEV-088, D-53): WinZip AES (AE-2)
// with CommonCrypto and the traditional PKWARE stream cipher ("ZipCrypto"). Passwords live only
// in memory and never reach a process argument.

/// Encrypts one entry's data stream.
protocol ZipEntryEncryptor: AnyObject {
    /// The bytes written before the encrypted data (AES salt + verifier, ZipCrypto header).
    var header: [UInt8] { get }
    /// Encrypts `bytes` in place.
    func encrypt(_ bytes: UnsafeMutableRawBufferPointer)
    /// The bytes written after the encrypted data (the AES authentication code).
    func trailer() -> [UInt8]
}

/// Fills `count` cryptographically secure random bytes (`arc4random_buf`).
func zipRandomBytes(_ count: Int) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: count)
    bytes.withUnsafeMutableBytes { arc4random_buf($0.baseAddress, count) }
    return bytes
}

// MARK: - WinZip AES

/// WinZip AES encryption (AE-2): PBKDF2-HMAC-SHA1 (1 000 iterations) derives the AES key, the
/// HMAC key and a 2-byte password verifier from a random salt; the data is encrypted with AES in
/// CTR mode with a little-endian counter starting at 1 and authenticated with HMAC-SHA1 truncated
/// to 10 bytes (https://www.winzip.com/en/support/aes-encryption/).
final class ZipAESEncryptor: ZipEntryEncryptor {
    static let iterations: UInt32 = 1_000
    static let authenticationCodeLength = 10

    let keyLength: Int
    let header: [UInt8]
    private let cryptor: CCCryptorRef
    private let hmac: UnsafeMutablePointer<CCHmacContext>
    private var counter = [UInt8](repeating: 0, count: 16)
    private var keystream = [UInt8]()
    private var keystreamPosition = 0
    private static let blocksPerBatch = 4_096

    /// - Parameters:
    ///   - keyBits: 128, 192 or 256.
    ///   - salt: the salt (random when `nil`; tests pass a fixed one).
    init(password: ArchivePassword, keyBits: Int = 256, salt: [UInt8]? = nil) throws {
        let keyLength = keyBits / 8
        self.keyLength = keyLength
        let saltLength = keyBits / 16
        let salt = salt ?? zipRandomBytes(saltLength)
        guard salt.count == saltLength, [16, 24, 32].contains(keyLength) else {
            throw ExplorerError(.unsupported, underlyingDescription: "invalid AES parameters")
        }
        let derived = try Self.deriveKeys(password: password, salt: salt, keyLength: keyLength)
        let encryptionKey = Array(derived[0..<keyLength])
        let authenticationKey = Array(derived[keyLength..<(2 * keyLength)])
        let verifier = Array(derived[(2 * keyLength)..<(2 * keyLength + 2)])
        header = salt + verifier

        var reference: CCCryptorRef?
        let status = encryptionKey.withUnsafeBytes { key in
            CCCryptorCreate(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                            key.baseAddress, keyLength, nil, &reference)
        }
        guard status == kCCSuccess, let reference else {
            throw ExplorerError(.underlying, domain: "CommonCrypto", code: Int(status), underlyingDescription: "CCCryptorCreate failed")
        }
        cryptor = reference
        let context = UnsafeMutablePointer<CCHmacContext>.allocate(capacity: 1)
        context.initialize(to: CCHmacContext())
        authenticationKey.withUnsafeBytes { key in
            CCHmacInit(context, CCHmacAlgorithm(kCCHmacAlgSHA1), key.baseAddress, keyLength)
        }
        hmac = context
    }

    deinit {
        CCCryptorRelease(cryptor)
        hmac.deinitialize(count: 1)
        hmac.deallocate()
    }

    /// PBKDF2-HMAC-SHA1 over the UTF-8 password: key + HMAC key + 2 verifier bytes.
    static func deriveKeys(password: ArchivePassword, salt: [UInt8], keyLength: Int) throws -> [UInt8] {
        let passwordChars = password.value.utf8.map { CChar(bitPattern: $0) }
        guard !passwordChars.isEmpty else { throw ExplorerError(.archiveError(.wrongPassword)) }
        var derived = [UInt8](repeating: 0, count: 2 * keyLength + 2)
        let status = passwordChars.withUnsafeBufferPointer { passwordPointer in
            salt.withUnsafeBufferPointer { saltPointer in
                derived.withUnsafeMutableBufferPointer { output in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passwordPointer.baseAddress, passwordChars.count,
                                         saltPointer.baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1),
                                         iterations, output.baseAddress, output.count)
                }
            }
        }
        guard status == kCCSuccess else {
            throw ExplorerError(.underlying, domain: "CommonCrypto", code: Int(status), underlyingDescription: "PBKDF2 failed")
        }
        return derived
    }

    func encrypt(_ bytes: UnsafeMutableRawBufferPointer) {
        guard !bytes.isEmpty, let target = bytes.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
        var index = 0
        while index < bytes.count {
            if keystreamPosition == keystream.count { refillKeystream() }
            let count = min(bytes.count - index, keystream.count - keystreamPosition)
            let start = keystreamPosition
            keystream.withUnsafeBufferPointer { stream in
                for offset in 0..<count { target[index + offset] ^= stream[start + offset] }
            }
            index += count
            keystreamPosition += count
        }
        CCHmacUpdate(hmac, bytes.baseAddress, bytes.count)
    }

    func trailer() -> [UInt8] {
        var digest = [UInt8](repeating: 0, count: Int(CC_SHA1_DIGEST_LENGTH))
        CCHmacFinal(hmac, &digest)
        return Array(digest.prefix(Self.authenticationCodeLength))
    }

    /// Encrypts a batch of counter blocks with AES-ECB (the CTR keystream).
    private func refillKeystream() {
        var blocks = [UInt8](repeating: 0, count: Self.blocksPerBatch * 16)
        for block in 0..<Self.blocksPerBatch {
            // Little-endian increment of the first 8 bytes (Gladman's fileenc.c, as WinZip does).
            var index = 0
            while index < 8 {
                counter[index] &+= 1
                if counter[index] != 0 { break }
                index += 1
            }
            for offset in 0..<16 { blocks[block * 16 + offset] = counter[offset] }
        }
        keystream = [UInt8](repeating: 0, count: blocks.count)
        var moved = 0
        _ = blocks.withUnsafeBytes { input in
            keystream.withUnsafeMutableBytes { output in
                CCCryptorUpdate(cryptor, input.baseAddress, input.count, output.baseAddress, output.count, &moved)
            }
        }
        keystreamPosition = 0
    }
}

// MARK: - ZipCrypto

/// The traditional PKWARE stream cipher (APPNOTE §6.1). The 12-byte header ends with the check
/// byte: the high byte of the CRC, or of the DOS time when the entry uses a data descriptor.
final class ZipCryptoEncryptor: ZipEntryEncryptor {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 != 0 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    private var key0: UInt32 = 0x1234_5678
    private var key1: UInt32 = 0x2345_6789
    private var key2: UInt32 = 0x3456_7890
    private(set) var header: [UInt8] = []

    /// - Parameters:
    ///   - checkByte: the last header byte (see the type description).
    ///   - randomHeader: 11 header bytes (random when `nil`; tests pass fixed ones).
    init(password: ArchivePassword, checkByte: UInt8, randomHeader: [UInt8]? = nil) {
        for byte in password.value.utf8 { updateKeys(byte) }
        var plain = randomHeader ?? zipRandomBytes(11)
        plain = Array(plain.prefix(11)) + [checkByte]
        header = plain.map { encryptByte($0) }
    }

    private static func crc(_ crc: UInt32, _ byte: UInt8) -> UInt32 {
        table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
    }

    private func updateKeys(_ byte: UInt8) {
        key0 = Self.crc(key0, byte)
        key1 = (key1 &+ (key0 & 0xFF)) &* 134_775_813 &+ 1
        key2 = Self.crc(key2, UInt8(truncatingIfNeeded: key1 >> 24))
    }

    private func streamByte() -> UInt8 {
        let temp = (key2 | 2) & 0xFFFF
        return UInt8(truncatingIfNeeded: (temp &* (temp ^ 1)) >> 8)
    }

    private func encryptByte(_ plain: UInt8) -> UInt8 {
        let cipher = plain ^ streamByte()
        updateKeys(plain)
        return cipher
    }

    func encrypt(_ bytes: UnsafeMutableRawBufferPointer) {
        for index in 0..<bytes.count { bytes[index] = encryptByte(bytes[index]) }
    }

    func trailer() -> [UInt8] { [] }
}

// MARK: - Password verification

/// Checks a password against an existing encrypted entry without decrypting its data (DEV-082:
/// new entries of an encrypted archive use the archive's password and method).
enum ZipPasswordVerifier {
    /// Whether `password` opens `entry`: the AES password verifier (2 bytes after the salt) or
    /// the ZipCrypto check byte (the last of the 12 decrypted header bytes).
    static func verify(_ password: ArchivePassword, entry: ZipFormat.CentralDirectoryEntry, in archive: ZipArchiveFile) throws -> Bool {
        let (_, dataOffset) = try archive.localHeader(of: entry)
        if let aes = entry.aes, let keyBits = aes.keyBits, let saltLength = aes.saltLength {
            let header = try archive.read(at: dataOffset, count: saltLength + 2)
            let salt = Array(header.prefix(saltLength))
            let derived = try ZipAESEncryptor.deriveKeys(password: password, salt: salt, keyLength: keyBits / 8)
            return Array(derived.suffix(2)) == Array(header.suffix(2))
        }
        let header = try archive.read(at: dataOffset, count: 12)
        var decryptor = ZipCryptoKeys(password: password)
        let plain = header.map { decryptor.decrypt($0) }
        let check = entry.flags.contains(.dataDescriptor) ? UInt8(truncatingIfNeeded: entry.dosTime >> 8) : UInt8(truncatingIfNeeded: entry.crc32 >> 24)
        return plain.last == check
    }
}

/// The key state of the traditional PKWARE cipher for decryption.
struct ZipCryptoKeys {
    private var key0: UInt32 = 0x1234_5678
    private var key1: UInt32 = 0x2345_6789
    private var key2: UInt32 = 0x3456_7890

    init(password: ArchivePassword) {
        for byte in password.value.utf8 { update(byte) }
    }

    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 != 0 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    private static func crc(_ crc: UInt32, _ byte: UInt8) -> UInt32 {
        table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8)
    }

    private mutating func update(_ byte: UInt8) {
        key0 = Self.crc(key0, byte)
        key1 = (key1 &+ (key0 & 0xFF)) &* 134_775_813 &+ 1
        key2 = Self.crc(key2, UInt8(truncatingIfNeeded: key1 >> 24))
    }

    mutating func decrypt(_ cipher: UInt8) -> UInt8 {
        let temp = (key2 | 2) & 0xFFFF
        let plain = cipher ^ UInt8(truncatingIfNeeded: (temp &* (temp ^ 1)) >> 8)
        update(plain)
        return plain
    }
}
