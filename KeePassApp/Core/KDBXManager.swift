import Foundation
import CryptoKit

final class KDBXManager {
    static let shared = KDBXManager()

    static let defaultPBKDF2Iterations: Int = 600_000
    static let currentFormatVersion: Int = 2

    private init() {}

    func createNewDatabase(name: String) -> KPXDatabase {
        KPXDatabase(
            entries: [], groups: [],
            metadata: KPXMetadata(
                name: name, description: nil,
                generator: "KeePassApp", databaseName: "\(name).kdbx"
            )
        )
    }

    func loadDatabase(from url: URL, password: String) async throws -> KPXDatabase {
        let data = try await Task.detached(priority: .userInitiated) { try Data(contentsOf: url) }.value
        return try await decryptDatabase(data: data, password: password)
    }

    func decryptDatabase(data: Data, password: String) async throws -> KPXDatabase {
        if let jsonDB = try? JSONDecoder().decode(JSONDatabase.self, from: data) {
            return jsonDB.toKPXDatabase()
        }
        return try await decryptKDBX(data: data, password: password)
    }

    func saveDatabase(_ database: KPXDatabase, to url: URL, password: String) async throws {
        let data = try await encryptKDBX(database: database, password: password)
        try await Task.detached(priority: .utility) {
            // Avoid .atomic: atomic writes create a temporary file in the same directory,
            // which fails on macOS for security-scoped URLs (sandbox only grants access to the
            // single selected file, not the directory).
            try data.write(to: url, options: [])
        }.value
    }

    func encryptDatabase(database: KPXDatabase, password: String) async throws -> Data {
        try await encryptKDBX(database: database, password: password)
    }

    /// Called from LockView when already on a background queue; keeps same behavior
    /// as before (does full encryption synchronously).
    func encryptDatabaseSync(database: KPXDatabase, password: String) throws -> Data {
        let plaintext = try JSONEncoder().encode(JSONDatabase(database))
        let salt = Crypto.randomBytes(count: 16)
        let nonce = Crypto.randomBytes(count: 12)
        // PBKDF2 is the expensive step; we're already on a background queue.
        let key = try Crypto.pbkdf2(password: password, salt: salt, iterations: Self.defaultPBKDF2Iterations)
        let sealedBox = try ChaChaPoly.seal(plaintext, using: SymmetricKey(data: key), nonce: ChaChaPoly.Nonce(data: nonce))
        let header = KDBXFileHeader(
            magic: "KPX", version: Self.currentFormatVersion,
            kdfIterations: Self.defaultPBKDF2Iterations,
            salt: salt, nonce: nonce, tag: sealedBox.tag
        )
        let headerData = try JSONEncoder().encode(header)
        var headerLengthLE = UInt32(headerData.count).littleEndian
        let headerLength = withUnsafeBytes(of: &headerLengthLE) { Data($0) }
        var result = Data(capacity: 4 + headerData.count + sealedBox.ciphertext.count)
        result.append(headerLength)
        result.append(headerData)
        result.append(sealedBox.ciphertext)
        return result
    }
}

// MARK: - File header

private struct KDBXFileHeader: Codable {
    let magic: String
    let version: Int
    let kdfIterations: Int
    let salt: Data
    let nonce: Data
    let tag: Data

    init(magic: String, version: Int, kdfIterations: Int, salt: Data, nonce: Data, tag: Data) {
        self.magic = magic; self.version = version; self.kdfIterations = kdfIterations
        self.salt = salt; self.nonce = nonce; self.tag = tag
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        magic = try c.decode(String.self, forKey: .magic)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        kdfIterations = try c.decodeIfPresent(Int.self, forKey: .kdfIterations) ?? 1_000
        salt = try c.decode(Data.self, forKey: .salt)
        nonce = try c.decode(Data.self, forKey: .nonce)
        tag = try c.decode(Data.self, forKey: .tag)
    }

    enum CodingKeys: String, CodingKey {
        case magic, version, kdfIterations, salt, nonce, tag
    }
}

// MARK: - Async encrypt/decrypt (PBKDF2 runs off main actor)

extension KDBXManager {
    private func encryptKDBX(database: KPXDatabase, password: String) async throws -> Data {
        let plaintext = try JSONEncoder().encode(JSONDatabase(database))
        let salt = Crypto.randomBytes(count: 16)
        let nonce = Crypto.randomBytes(count: 12)

        let key = try await Task.detached(priority: .userInitiated) {
            try Crypto.pbkdf2(password: password, salt: salt, iterations: Self.defaultPBKDF2Iterations)
        }.value

        let sealedBox = try ChaChaPoly.seal(plaintext, using: SymmetricKey(data: key), nonce: ChaChaPoly.Nonce(data: nonce))
        let header = KDBXFileHeader(
            magic: "KPX", version: Self.currentFormatVersion,
            kdfIterations: Self.defaultPBKDF2Iterations,
            salt: salt, nonce: nonce, tag: sealedBox.tag
        )
        let headerData = try JSONEncoder().encode(header)
        var hdrLenLE = UInt32(headerData.count).littleEndian
        let hdrLen = withUnsafeBytes(of: &hdrLenLE) { Data($0) }
        var result = Data(capacity: 4 + headerData.count + sealedBox.ciphertext.count)
        result.append(hdrLen); result.append(headerData); result.append(sealedBox.ciphertext)
        return result
    }

    private func decryptKDBX(data: Data, password: String) async throws -> KPXDatabase {
        guard data.count >= 4 else { throw KDBXError.invalidFormat }
        var offset = 0
        let hdrLen = data.prefix(4).enumerated().reduce(UInt32(0)) { result, byte in
            result | (UInt32(byte.element) << UInt32(byte.offset * 8))
        }
        offset += 4
        guard offset + Int(hdrLen) <= data.count else { throw KDBXError.invalidFormat }
        let headerData = data[offset..<offset+Int(hdrLen)]
        offset += Int(hdrLen)
        guard let header = try? JSONDecoder().decode(KDBXFileHeader.self, from: headerData),
              header.magic == "KPX" else { throw KDBXError.invalidFormat }

        let ciphertext = data[offset...]
        let key = try await Task.detached(priority: .userInitiated) {
            try Crypto.pbkdf2(password: password, salt: header.salt, iterations: header.kdfIterations)
        }.value
        let sealedBox = try ChaChaPoly.SealedBox(
            nonce: ChaChaPoly.Nonce(data: header.nonce),
            ciphertext: ciphertext, tag: header.tag
        )
        let decrypted = try ChaChaPoly.open(sealedBox, using: SymmetricKey(data: key))
        return try JSONDecoder().decode(JSONDatabase.self, from: decrypted).toKPXDatabase()
    }
}

enum KDBXError: Error, LocalizedError {
    case invalidMagicNumber, unsupportedVersion(UInt16), decryptionFailed
    case invalidFormat, unsupportedFormat, invalidPasswordOrFormat, keyDerivationFailed

    var errorDescription: String? {
        switch self {
        case .invalidMagicNumber: return "无效的魔数"
        case .unsupportedVersion(let v): return "不支持的版本 \(v)"
        case .decryptionFailed: return "解密失败"
        case .invalidFormat: return "无效的文件格式"
        case .unsupportedFormat: return "不支持的格式"
        case .invalidPasswordOrFormat: return "密码错误或文件格式无效"
        case .keyDerivationFailed: return "密钥派生失败"
        }
    }
}

// MARK: - Helper Types (reserved for future KDBX4 support)

struct KDBXHeader {
    var cipher = Data(), comment: String?
    var masterSeed = Data(), transformSeed = Data(), transformRounds: UInt64 = 0
    var encryptionIV = Data(), protectedStreamKey = Data(), streamStartBytes = Data()
    var innerRandomStreamId: UInt32 = 0
    var kdfParameters = [String: VariantValue](), publicCustomData = [String: VariantValue]()
}

enum VariantValue {
    case uint32(UInt32), uint64(UInt64), bool(Bool)
    case int32(Int32), int64(Int64), string(String), data(Data)
}
