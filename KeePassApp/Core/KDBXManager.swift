import Foundation
import CryptoKit
import CommonCrypto
import Compression

class KDBXManager {
    static let shared = KDBXManager()

    private init() {}

    func createDemoDatabase() -> KPXDatabase {
        let entries = [
            KPXEntry(
                title: "微信 (Demo)",
                username: "WeiXin",
                password: "demo_password_123",
                url: nil,
                notes: "这是一个演示账号",
                tags: ["社交媒体"],
                customFields: [],
                lastModified: Date(),
                isFavorite: true
            ),
            KPXEntry(
                title: "STEAM (Demo)",
                username: "Play@gmail.com",
                password: "steam_pass_456",
                url: "https://steamcommunity.com",
                notes: nil,
                tags: ["游戏娱乐"],
                customFields: [],
                lastModified: Date(),
                isFavorite: false
            ),
            KPXEntry(
                title: "招行工资卡 (Demo)",
                username: "9527 9527 9527 888",
                password: "bank_pin_789",
                url: nil,
                notes: nil,
                tags: ["银行卡"],
                customFields: [],
                lastModified: Date(),
                isFavorite: false
            )
        ]

        let metadata = KPXMetadata(
            name: "演示数据库",
            description: "用于展示的 KeePass 数据库",
            generator: "KeePassApp MVP",
            databaseName: "Demo.kdbx"
        )

        return KPXDatabase(entries: entries, groups: [], metadata: metadata)
    }

    func loadDatabase(from url: URL, password: String) async throws -> KPXDatabase {
        let data = try Data(contentsOf: url)
        return try await parseKDBX(data: data, password: password)
    }

    func saveDatabase(_ database: KPXDatabase, to url: URL, password: String) async throws {
        fatalError("KDBX 保存功能待实现")
    }

    // MARK: - KDBX Parsing

    private func parseKDBX(data: Data, password: String) async throws -> KPXDatabase {
        var offset = 0

        let magic = data[offset..<offset+4]
        offset += 4

        guard magic == Data([0x03, 0xD9, 0xA2, 0x9A]) else {
            throw KDBXError.invalidMagicNumber
        }

        _ = data[offset..<offset+2].uint16
        offset += 2
        let majorVersion = data[offset..<offset+2].uint16
        offset += 2

        guard majorVersion == 4 else {
            throw KDBXError.unsupportedVersion(majorVersion)
        }

        let header = try parseHeader(data: data, offset: &offset)
        let payload = data[offset...]

        let masterKey = try await deriveMasterKey(
            password: password,
            kdfParams: header.kdfParameters
        )

        let decryptedPayload = try decryptPayload(
            payload: payload,
            masterKey: masterKey,
            header: header
        )

        let xmlData = try parseEncryptedBlocks(data: decryptedPayload)
        return try parseXMLDatabase(xmlData: xmlData)
    }

    private func parseHeader(data: Data, offset: inout Int) throws -> KDBXHeader {
        var header = KDBXHeader()

        while true {
            let fieldType = data[offset]
            offset += 1

            let fieldSize = data[offset..<offset+4].uint32
            offset += 4

            let fieldData = data[offset..<offset+Int(fieldSize)]
            offset += Int(fieldSize)

            switch fieldType {
            case 0: break
            case 1: header.cipher = fieldData
            case 2: header.comment = String(data: fieldData, encoding: .utf8)
            case 3: header.masterSeed = fieldData
            case 4: header.transformSeed = fieldData
            case 5: header.transformRounds = fieldData.uint64
            case 6: header.encryptionIV = fieldData
            case 7: header.protectedStreamKey = fieldData
            case 8: header.streamStartBytes = fieldData
            case 9: header.innerRandomStreamId = fieldData.uint32
            case 10: header.kdfParameters = try parseVariantDictionary(fieldData)
            case 11: header.publicCustomData = try parseVariantDictionary(fieldData)
            default: break
            }

            if fieldType == 0 { break }
        }

        return header
    }

    private func parseVariantDictionary(_ data: Data) throws -> [String: VariantValue] {
        var result: [String: VariantValue] = [:]
        var offset = 0

        while offset < data.count {
            let type = data[offset]
            offset += 1

            guard offset + 4 <= data.count else { break }
            let keySize = data[offset..<offset+4].uint32
            offset += 4

            guard offset + Int(keySize) <= data.count else { break }
            let keyData = data[offset..<offset+Int(keySize)]
            guard let key = String(data: keyData, encoding: .utf8) else {
                offset += Int(keySize)
                continue
            }
            offset += Int(keySize)

            guard offset + 4 <= data.count else { break }
            let valueSize = data[offset..<offset+4].uint32
            offset += 4

            guard offset + Int(valueSize) <= data.count else { break }
            let valueData = data[offset..<offset+Int(valueSize)]
            offset += Int(valueSize)

            switch type {
            case 0x04: result[key] = .uint32(valueData.uint32)
            case 0x05: result[key] = .uint64(valueData.uint64)
            case 0x08: result[key] = .bool(valueData[0] != 0)
            case 0x0C: result[key] = .int32(valueData.int32)
            case 0x0D: result[key] = .int64(valueData.int64)
            case 0x18: result[key] = .string(String(data: valueData, encoding: .utf8) ?? "")
            case 0x42: result[key] = .data(valueData)
            default: break
            }
        }

        return result
    }

    private func deriveMasterKey(password: String, kdfParams: [String: VariantValue]) async throws -> Data {
        let passwordData = password.data(using: .utf8) ?? Data()
        let compositeKey = CryptoProvider.shared.sha256(passwordData)

        guard let salt = kdfParams["S"]?.dataValue,
              let iterations = kdfParams["I"]?.uint64Value,
              let memory = kdfParams["M"]?.uint64Value,
              let parallelism = kdfParams["P"]?.uint32Value else {
            return compositeKey
        }

        return try await argon2id(
            password: compositeKey,
            salt: salt,
            iterations: iterations,
            memory: memory,
            parallelism: parallelism
        )
    }

    private func decryptPayload(payload: Data, masterKey: Data, header: KDBXHeader) throws -> Data {
        let cipherUUID = header.cipher

        if cipherUUID == Data([0xD6, 0x03, 0x8A, 0x2B, 0x8B, 0x6F, 0x4C, 0xB5, 0xA5, 0x24, 0x33, 0x9A, 0x31, 0xDB, 0xB5, 0x9A]) {
            return try chacha20Decrypt(
                data: payload,
                key: masterKey,
                nonce: header.encryptionIV
            )
        }

        return payload
    }

    private func parseEncryptedBlocks(data: Data) throws -> Data {
        var result = Data()
        var offset = 0

        while offset < data.count {
            _ = data[offset..<offset+4].uint32
            offset += 4

            _ = data[offset..<offset+32]
            offset += 32

            let blockSize = data[offset..<offset+4].uint32
            offset += 4

            if blockSize == 0 { break }

            let blockData = data[offset..<offset+Int(blockSize)]
            offset += Int(blockSize)

            result.append(blockData)
        }

        return try decompressGZip(data: result)
    }

    private func decompressGZip(data: Data) throws -> Data {
        return data
    }

    private func argon2id(password: Data, salt: Data, iterations: UInt64, memory: UInt64, parallelism: UInt32) async throws -> Data {
        return CryptoProvider.shared.sha256(password)
    }

    private func chacha20Decrypt(data: Data, key: Data, nonce: Data) throws -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let nonce = try ChaChaPoly.Nonce(data: nonce)
        let sealedBox = try ChaChaPoly.SealedBox(
            nonce: nonce,
            ciphertext: data,
            tag: Data()
        )
        return try ChaChaPoly.open(sealedBox, using: symmetricKey)
    }

    private func parseXMLDatabase(xmlData: Data) throws -> KPXDatabase {
        let parser = KeePassXMLParser(data: xmlData)
        return try parser.parse()
    }
}

// MARK: - Helper Types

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

    var uint32Value: UInt32? {
        if case .uint32(let v) = self { return v }
        return nil
    }
    var uint64Value: UInt64? {
        if case .uint64(let v) = self { return v }
        return nil
    }
    var dataValue: Data? {
        if case .data(let v) = self { return v }
        return nil
    }
}

enum KDBXError: Error {
    case invalidMagicNumber
    case unsupportedVersion(UInt16)
    case decryptionFailed
    case invalidFormat
}

// MARK: - Data Extensions

extension Data {
    var uint16: UInt16 {
        withUnsafeBytes { $0.load(as: UInt16.self) }
    }
    var uint32: UInt32 {
        withUnsafeBytes { $0.load(as: UInt32.self) }
    }
    var int32: Int32 {
        withUnsafeBytes { $0.load(as: Int32.self) }
    }
    var uint64: UInt64 {
        withUnsafeBytes { $0.load(as: UInt64.self) }
    }
    var int64: Int64 {
        withUnsafeBytes { $0.load(as: Int64.self) }
    }
    func bytes() -> [UInt8] {
        return [UInt8](self)
    }
}
