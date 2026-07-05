import Foundation
import CryptoKit
import CommonCrypto
import Security

/// Pure crypto helpers. Exposed as free functions + static API on `Crypto`
/// so they are usable from any actor (no @MainActor isolation).
enum Crypto {

    static func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }
    static func sha512(_ data: Data) -> Data { Data(SHA512.hash(data: data)) }
    static func hmacSHA256(key: Data, data: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key)))
    }

    static func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        precondition(SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess)
        return Data(bytes)
    }

    static func pbkdf2(password: String, salt: Data, iterations: Int, keyLength: Int = 32) throws -> Data {
        let passwordData = Array(password.utf8)
        let saltArray = Array(salt)
        var derivedKey = [UInt8](repeating: 0, count: keyLength)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2),
            passwordData, passwordData.count,
            saltArray, saltArray.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
            UInt32(iterations),
            &derivedKey, derivedKey.count
        )
        guard status == kCCSuccess else {
            throw NSError(domain: "Crypto", code: -1, userInfo: [NSLocalizedDescriptionKey: "密钥派生失败"])
        }
        return Data(derivedKey)
    }
}

/// Kept for backward compatibility with existing call sites.
final class CryptoProvider {
    nonisolated(unsafe) static let shared = CryptoProvider()
    private init() {}

    func sha256(_ data: Data) -> Data { Crypto.sha256(data) }
    func sha512(_ data: Data) -> Data { Crypto.sha512(data) }
    func hmacSHA256(key: Data, data: Data) -> Data { Crypto.hmacSHA256(key: key, data: data) }
    func randomBytes(count: Int) -> Data { Crypto.randomBytes(count: count) }
    func pbkdf2(password: String, salt: Data, iterations: Int, keyLength: Int = 32) throws -> Data {
        try Crypto.pbkdf2(password: password, salt: salt, iterations: iterations, keyLength: keyLength)
    }
}
