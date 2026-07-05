import Foundation
import CryptoKit

final class KDBXManager: @unchecked Sendable {
    static let shared = KDBXManager()

    static let defaultPBKDF2Iterations: Int = 600_000
    static let currentFormatVersion: Int = 2

    private init() {}

    func createNewDatabase(name: String) -> KPXDatabase {
        let metadata = KPXMetadata(
            name: name,
            description: nil,
            generator: "KeePassApp",
            databaseName: "\(name).kdbx"
        )
        return KPXDatabase(entries: [], groups: [], metadata: metadata)
    }

    func loadDatabase(from url: URL, password: String) async throws -> KPXDatabase {
        let data = try await Task.detached(priority: .userInitiated) {
            try Data(contentsOf: url)
        }.value

        if let jsonDB = try? JSONDecoder().decode(JSONDatabase.self, from: data) {
            return jsonDB.toKPXDatabase()
        }

        return try await Task.detached(priority: .userInitiated) { [self] in
            try decryptDatabase(data: data, password: password)
        }.value
    }

    func saveDatabase(_ database: KPXDatabase, to url: URL, password: String) async throws {
        let data = try await encryptDatabase(database: database, password: password)
        try await Task.detached(priority: .utility) {
            try data.write(to: url, options: Data.WritingOptions.atomic)
        }.value
    }

    private struct FileHeader: Codable {
        let magic: String
        let version: Int
        let kdfIterations: Int
        let salt: Data
        let nonce: Data
        let tag: Data

        enum CodingKeys: String, CodingKey {
            case magic, version, kdfIterations, salt, nonce, tag
        }

        init(magic: String, version: Int, kdfIterations: Int, salt: Data, nonce: Data, tag: Data) {
            self.magic = magic
            self.version = version
            self.kdfIterations = kdfIterations
            self.salt = salt
            self.nonce = nonce
            self.tag = tag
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
    }

    func encryptDatabase(database: KPXDatabase, password: String) async throws -> Data {
        try await Task.detached(priority: .userInitiated) { [self] in
            try encryptDatabaseSync(database: database, password: password)
        }.value
    }

    nonisolated func encryptDatabaseSync(database: KPXDatabase, password: String) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let jsonDB = JSONDatabase(database)
        let plaintext = try encoder.encode(jsonDB)

        let crypto = CryptoProvider.shared
        let salt = crypto.randomBytes(count: 16)
        let nonce = crypto.randomBytes(count: 12)

        let key = try crypto.pbkdf2(password: password, salt: salt, iterations: Self.defaultPBKDF2Iterations)
        let symmetricKey = SymmetricKey(data: key)

        let sealedBox = try ChaChaPoly.seal(plaintext, using: symmetricKey, nonce: ChaChaPoly.Nonce(data: nonce))

        let header = FileHeader(
            magic: "KPX",
            version: Self.currentFormatVersion,
            kdfIterations: Self.defaultPBKDF2Iterations,
            salt: salt,
            nonce: nonce,
            tag: sealedBox.tag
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

    private nonisolated func decryptDatabase(data: Data, password: String) throws -> KPXDatabase {
        guard data.count >= 4 else {
            throw KDBXError.invalidFormat
        }

        var offset = 0
        let headerLength = data.withUnsafeBytes { ptr -> UInt32 in
            let raw = ptr.load(fromByteOffset: offset, as: UInt32.self)
            return UInt32(littleEndian: raw)
        }
        offset += 4

        guard offset + Int(headerLength) <= data.count else {
            throw KDBXError.invalidFormat
        }

        let headerData = data[offset..<offset+Int(headerLength)]
        offset += Int(headerLength)

        guard let header = try? JSONDecoder().decode(FileHeader.self, from: headerData) else {
            throw KDBXError.invalidFormat
        }

        guard header.magic == "KPX" else {
            throw KDBXError.invalidFormat
        }

        let ciphertext = data[offset...]

        let key = try CryptoProvider.shared.pbkdf2(password: password, salt: header.salt, iterations: header.kdfIterations)
        let symmetricKey = SymmetricKey(data: key)

        let sealedBox = try ChaChaPoly.SealedBox(
            nonce: ChaChaPoly.Nonce(data: header.nonce),
            ciphertext: ciphertext,
            tag: header.tag
        )

        let decrypted = try ChaChaPoly.open(sealedBox, using: symmetricKey)
        let jsonDB = try JSONDecoder().decode(JSONDatabase.self, from: decrypted)

        return jsonDB.toKPXDatabase()
    }
}

enum KDBXError: Error, LocalizedError {
    case invalidMagicNumber
    case unsupportedVersion(UInt16)
    case decryptionFailed
    case invalidFormat
    case unsupportedFormat
    case invalidPasswordOrFormat
    case keyDerivationFailed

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

// MARK: - Helper Types (reserved for future KDBX4 format support)

struct KDBXHeader {
    var cipher: Data = Data()
    var comment: String?
    var masterSeed: Data = Data()
    var transformSeed: Data = Data()
    var transformRounds: UInt64 = 0
    var encryptionIV: Data = Data()
    var protectedStreamKey: Data = Data()
    var streamStartBytes: Data = Data()
    var innerRandomStreamId: UInt32 = 0
    var kdfParameters: [String: VariantValue] = [:]
    var publicCustomData: [String: VariantValue] = [:]
}

enum VariantValue {
    case uint32(UInt32)
    case uint64(UInt64)
    case bool(Bool)
    case int32(Int32)
    case int64(Int64)
    case string(String)
    case data(Data)
}
