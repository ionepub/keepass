import SwiftUI
import UniformTypeIdentifiers

struct LockView: View {
    @EnvironmentObject var appState: AppState
    @State private var password = ""
    @State private var showingFilePicker = false
    @FocusState private var isPasswordFocused: Bool

    var body: some View {
        VStack(spacing: 30) {
            Spacer()

            Image(systemName: "lock.shield.fill")
                .font(.system(size: 80))
                .foregroundColor(.green)

            Text("KeePass 密码管理器")
                .font(.title)
                .fontWeight(.medium)

            VStack(spacing: 16) {
                SecureField("输入主密码", text: $password)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 300)
                    .focused($isPasswordFocused)

                Button(action: unlockWithDemo) {
                    Text("使用演示数据库")
                        .frame(width: 300)
                        .padding()
                        .background(Color.green)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)

                Button(action: { showingFilePicker = true }) {
                    Text("选择 KDBX 文件")
                        .frame(width: 300)
                        .padding()
                        .background(Color.gray.opacity(0.2))
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }

            Spacer()
        }
        .padding()
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [UTType(filenameExtension: "kdbx") ?? .data]
        ) { result in
            if case .success(let url) = result {
                loadDatabase(from: url)
            }
        }
        .onAppear {
            isPasswordFocused = true
        }
    }

    private func unlockWithDemo() {
        appState.database = KDBXManager.shared.createDemoDatabase()
        appState.isLocked = false
    }

    private func loadDatabase(from url: URL) {
        Task {
            do {
                let db = try await KDBXManager.shared.loadDatabase(
                    from: url,
                    password: password
                )
                await MainActor.run {
                    appState.database = db
                    appState.isLocked = false
                }
            } catch {
                print("加载失败: \(error)")
            }
        }
    }
}

struct LockView_Previews: PreviewProvider {
    static var previews: some View {
        LockView()
            .environmentObject(AppState())
    }
}
