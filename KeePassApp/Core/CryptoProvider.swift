import Foundation
import CryptoKit
import CommonCrypto
import Security

final class CryptoProvider: @unchecked Sendable {
    static let shared = CryptoProvider()

    private init() {}

    nonisolated func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    nonisolated func sha512(_ data: Data) -> Data {
        Data(SHA512.hash(data: data))
    }

    nonisolated func hmacSHA256(key: Data, data: Data) -> Data {
        let key = SymmetricKey(data: key)
        return Data(HMAC<SHA256>.authenticationCode(for: data, using: key))
    }

    nonisolated func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        precondition(SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess)
        return Data(bytes)
    }

    nonisolated func pbkdf2(password: String, salt: Data, iterations: Int, keyLength: Int = 32) throws -> Data {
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
            throw NSError(domain: "CryptoProvider", code: -1, userInfo: [NSLocalizedDescriptionKey: "密钥派生失败"])
        }

        return Data(derivedKey)
    }
}
