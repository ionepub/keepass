import SwiftUI
import Combine
import CryptoKit

struct TOTPView: View {
    @EnvironmentObject var appState: AppState
    @State private var showingAddTOTP = false
    @State private var totpCodes: [TOTPCode] = []
    @State private var timer: Timer?
    @State private var progress: Double = 1.0

    var body: some View {
        List {
            if totpCodes.isEmpty {
                ContentUnavailableView(
                    "暂无动态密码",
                    systemImage: "key.viewfinder",
                    description: Text("点击右上角添加 TOTP 令牌")
                )
            } else {
                Section {
                    ForEach(totpCodes) { code in
                        TOTPRowView(code: code, progress: progress)
                    }
                    .onDelete(perform: delete)
                }
            }
        }
        .navigationTitle("动态密码")
        .toolbar {
            Button(action: { showingAddTOTP = true }) {
                Image(systemName: "plus")
            }
        }
        .sheet(isPresented: $showingAddTOTP) {
            AddTOTPView(onAdd: addTOTP)
        }
        .onAppear {
            loadTOTPCodes()
            startTimer()
        }
        .onDisappear {
            timer?.invalidate()
        }
    }

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            let now = Date().timeIntervalSince1970
            let remaining = 30 - (now.truncatingRemainder(dividingBy: 30))
            progress = remaining / 30
            updateCodes()
        }
    }

    private func updateCodes() {
        totpCodes = totpCodes.map { code in
            var mutable = code
            mutable.currentCode = TOTPGenerator.generate(secret: code.secret)
            return mutable
        }
    }

    private func addTOTP(name: String, secret: String) {
        let code = TOTPCode(
            name: name,
            issuer: "",
            secret: secret,
            currentCode: TOTPGenerator.generate(secret: secret)
        )
        totpCodes.append(code)
        saveTOTPCodes()
    }

    private func delete(at offsets: IndexSet) {
        totpCodes.remove(atOffsets: offsets)
        saveTOTPCodes()
    }

    private func loadTOTPCodes() {
        if let data = UserDefaults.standard.data(forKey: "TOTPCodes"),
           let codes = try? JSONDecoder().decode([TOTPCode].self, from: data) {
            totpCodes = codes
            updateCodes()
        }
    }

    private func saveTOTPCodes() {
        if let data = try? JSONEncoder().encode(totpCodes) {
            UserDefaults.standard.set(data, forKey: "TOTPCodes")
        }
    }
}

struct TOTPRowView: View {
    let code: TOTPCode
    let progress: Double
    @State private var copied = false

    var body: some View {
        HStack {
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.green, lineWidth: 3)
                .frame(width: 36, height: 36)
                .rotationEffect(.degrees(-90))
                .overlay(
                    Text(String(Int(ceil(progress * 30))))
                        .font(.caption)
                        .foregroundColor(.secondary)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(code.name)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Text(formattedCode)
                    .font(.system(.title2, design: .monospaced))
                    .fontWeight(.medium)
            }

            Spacer()

            Button(action: copyCode) {
                Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc")
                    .foregroundColor(copied ? .green : .accentColor)
            }
        }
        .padding(.vertical, 8)
    }

    private var formattedCode: String {
        let code = code.currentCode
        guard code.count == 6 else { return code }
        let index = code.index(code.startIndex, offsetBy: 3)
        return code[..<index] + " " + code[index...]
    }

    private func copyCode() {
        Pasteboard.setString(code.currentCode.replacingOccurrences(of: " ", with: ""))
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            Pasteboard.clear()
        }
    }
}

struct AddTOTPView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var secret = ""
    @State private var issuer = ""
    let onAdd: (String, String) -> Void

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 20) {
            Text("添加 TOTP")
                .font(.title2)
                .fontWeight(.semibold)

            GroupBox("令牌信息") {
                tokenFields
                    .padding(.top, 6)
            }

            HStack {
                Spacer()
                Button("取消", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("添加", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(secret.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 560)
        #else
        NavigationStack {
            Form {
                Section("令牌信息") {
                    tokenFields
                }

                Section {
                    Button("添加", action: add)
                        .disabled(secret.isEmpty)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("添加 TOTP")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        #endif
    }

    private var tokenFields: some View {
        VStack(spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Text("账号名称")
                    .frame(width: 72, alignment: .trailing)
                    .foregroundColor(.secondary)
                TextField("", text: $name)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
            }
            HStack(alignment: .center, spacing: 12) {
                Text("密钥")
                    .frame(width: 72, alignment: .trailing)
                    .foregroundColor(.secondary)
                TextField("Base32", text: $secret)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .frame(maxWidth: .infinity)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif
            }
        }
        .padding(.vertical, 2)
    }

    private func add() {
        onAdd(name.isEmpty ? "未命名" : name, secret.uppercased())
        dismiss()
    }
}

struct TOTPCode: Identifiable, Codable {
    let id = UUID()
    var name: String
    var issuer: String
    var secret: String
    var currentCode: String = ""

    enum CodingKeys: String, CodingKey {
        case id, name, issuer, secret
    }
}

class TOTPGenerator {
    static func generate(secret: String, digits: Int = 6, period: TimeInterval = 30) -> String {
        let counter = UInt64(Date().timeIntervalSince1970 / period)
        return generate(secret: secret, counter: counter, digits: digits)
    }

    static func generate(secret: String, counter: UInt64, digits: Int = 6) -> String {
        let keyData = base32Decode(secret.uppercased())
        guard !keyData.isEmpty else { return "------" }

        var bigEndianCounter = counter.bigEndian
        let counterData = Data(bytes: &bigEndianCounter, count: MemoryLayout<UInt64>.size)

        let key = SymmetricKey(data: keyData)

        let hmac = HMAC<Insecure.SHA1>.authenticationCode(for: counterData, using: key)
        let hmacData = Data(hmac)

        let offset = Int(hmacData.last ?? 0) & 0x0F
        let fourBytes = hmacData.subdata(in: offset..<offset+4)
        let uint32Value = fourBytes.withUnsafeBytes { $0.load(as: UInt32.self) }.bigEndian
        let truncated = uint32Value & 0x7FFFFFFF

        let modulo = pow(10, Double(digits))
        let code = String(format: "%0\(digits)d", truncated % UInt32(modulo))

        return code
    }

    private static func base32Decode(_ string: String) -> Data {
        let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
        let lookup: [Character: UInt8] = Dictionary(
            uniqueKeysWithValues: alphabet.enumerated().map { ($0.element, UInt8($0.offset)) }
        )

        var result = Data()
        var buffer: UInt64 = 0
        var bitsLeft = 0

        for char in string where char != "=" {
            guard let value = lookup[char] else { continue }
            buffer = (buffer << 5) | UInt64(value)
            bitsLeft += 5

            if bitsLeft >= 8 {
                bitsLeft -= 8
                result.append(UInt8((buffer >> bitsLeft) & 0xFF))
            }
        }

        return result
    }
}

