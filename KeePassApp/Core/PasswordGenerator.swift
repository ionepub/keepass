import Foundation
import Security

struct PasswordGenerator: Sendable {
    var length: Int = 16
    var includeUppercase: Bool = true
    var includeLowercase: Bool = true
    var includeNumbers: Bool = true
    var includeSymbols: Bool = false

    private static let uppercase = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    private static let lowercase = "abcdefghijklmnopqrstuvwxyz"
    private static let numbers = "0123456789"
    private static let symbols = "!@#$%^&*()_+-=[]{}|;:,.<>?"

    func generate() -> String {
        var charset = ""
        if includeUppercase { charset += Self.uppercase }
        if includeLowercase { charset += Self.lowercase }
        if includeNumbers { charset += Self.numbers }
        if includeSymbols { charset += Self.symbols }
        guard !charset.isEmpty else { return "" }

        let chars = Array(charset.utf8)
        var result = [UInt8](repeating: 0, count: length)
        for i in 0..<length {
            var randomByte: UInt8 = 0
            guard SecRandomCopyBytes(kSecRandomDefault, 1, &randomByte) == errSecSuccess else {
                return String((0..<length).map { _ in charset.randomElement()! })
            }
            result[i] = chars[Int(randomByte) % chars.count]
        }
        return String(bytes: result, encoding: .utf8) ?? ""
    }
}
