import Foundation
import CryptoKit
import CommonCrypto

class CryptoProvider {
    static let shared = CryptoProvider()

    private init() {}

    func sha256(_ data: Data) -> Data {
        let hash = SHA256.hash(data: data)
        return Data(hash)
    }

    func sha512(_ data: Data) -> Data {
        let hash = SHA512.hash(data: data)
        return Data(hash)
    }

    func hmacSHA256(key: Data, data: Data) -> Data {
        let key = SymmetricKey(data: key)
        let signature = HMAC<SHA256>.authenticationCode(for: data, using: key)
        return Data(signature)
    }

    func randomBytes(count: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return Data(bytes)
    }
}

// MARK: - AES Decryption
extension CryptoProvider {
    func aesDecrypt(ciphertext: Data, key: Data, iv: Data) throws -> Data {
        let symmetricKey = SymmetricKey(data: key)
        let nonce = try AES.GCM.Nonce(data: iv)

        let sealedBox = try AES.GCM.SealedBox(
            nonce: nonce,
            ciphertext: ciphertext,
            tag: Data()
        )

        return try AES.GCM.open(sealedBox, using: symmetricKey)
    }
}
