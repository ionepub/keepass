import SwiftUI

struct WebDAVSettingsView: View {
    @EnvironmentObject var appState: AppState

    @State private var isEnabled = false
    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var remoteFilename = ""
    @State private var isEditing = false

    @State private var statusMessage = ""
    @State private var statusColor: Color = .secondary
    @State private var isWorking = false
    @State private var showingPassword = false

    var body: some View {
        List {
            Section {
                Toggle("启用 WebDAV 同步", isOn: $isEnabled)
                    .onChange(of: isEnabled) { _, newValue in
                        if !newValue {
                            // Turn off
                            isEditing = false
                            appState.clearWebDAVConfig()
                            resetFormFromConfig()
                            statusMessage = "已关闭同步"
                            statusColor = .secondary
                        } else {
                            isEditing = true
                            if remoteFilename.isEmpty, let url = appState.databaseFileURL {
                                remoteFilename = url.lastPathComponent
                            }
                        }
                    }
            } footer: {
                Text("正在为「\(appState.currentDatabaseName ?? "当前数据库")」配置同步。开启后，本地数据库的修改会自动上传到 WebDAV 服务器；你也可以在其他设备从 WebDAV 打开同一数据库实现多端同步。")
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isEnabled {
                Section {
                    HStack(alignment: .center, spacing: 12) {
                        Text("地址")
                            .frame(width: 68, alignment: .trailing)
                            .foregroundColor(.secondary)
                        TextField("https://dav.example.com/", text: $serverURL)
                            .textFieldStyle(.roundedBorder)
                            .disableAutocorrection(true)
                            #if os(iOS)
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .autocapitalization(.none)
                            #endif
                    }

                    HStack(alignment: .center, spacing: 12) {
                        Text("用户名")
                            .frame(width: 68, alignment: .trailing)
                            .foregroundColor(.secondary)
                        TextField("", text: $username)
                            .textFieldStyle(.roundedBorder)
                            .disableAutocorrection(true)
                            #if os(iOS)
                            .autocapitalization(.none)
                            #endif
                    }

                    HStack(alignment: .center, spacing: 12) {
                        Text("密码")
                            .frame(width: 68, alignment: .trailing)
                            .foregroundColor(.secondary)
                        Group {
                            if showingPassword {
                                TextField("", text: $password)
                            } else {
                                SecureField("", text: $password)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        Button {
                            showingPassword.toggle()
                        } label: {
                            Image(systemName: showingPassword ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(alignment: .center, spacing: 12) {
                        Text("文件名")
                            .frame(width: 68, alignment: .trailing)
                            .foregroundColor(.secondary)
                        TextField("mydb.kdbx 或 folder/mydb.kdbx", text: $remoteFilename)
                            .textFieldStyle(.roundedBorder)
                            .disableAutocorrection(true)
                            #if os(iOS)
                            .autocapitalization(.none)
                            #endif
                    }

                    if URL(string: serverURL) != nil, !serverURL.lowercased().hasPrefix("https://") {
                        Label("建议使用 HTTPS 以保障密码安全", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundColor(.orange)
                    }
                } header: {
                    Text("服务器配置")
                } footer: {
                    Text("文件名可包含子目录（如 folder/mydb.kdbx），不存在的目录会自动创建。坚果云用户：地址填 https://dav.jianguoyun.com/dav/ 即可，文件名直接从 dav 根目录起算（如 webdavtest/mydb.kdbx），无需加「我的坚果云」前缀。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section {
                    HStack {
                        if isWorking {
                            ProgressView()
                                .controlSize(.small)
                                .padding(.trailing, 4)
                        }
                        Text(statusMessage.isEmpty ? "未测试" : statusMessage)
                            .foregroundColor(statusColor)
                            .font(.footnote)
                    }

                    HStack(spacing: 12) {
                        Button(action: testConnection) {
                            Label("测试连接", systemImage: "bolt.horizontal.circle")
                        }
                        .disabled(isWorking || !formIsValid)
                        .buttonStyle(.bordered)

                        Button(action: saveAndSync) {
                            Label("保存并同步", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .disabled(isWorking || !formIsValid)
                        .buttonStyle(.borderedProminent)
                    }
                    .disabled(!formIsValid)
                } header: {
                    Text("连接状态")
                }

                if case .synced(let date) = appState.webdavStatus {
                    Section {
                        HStack {
                            Text("上次同步")
                            Spacer()
                            Text(date.formatted(date: .abbreviated, time: .shortened))
                                .foregroundColor(.secondary)
                        }
                    }
                }

                if case .conflict = appState.webdavStatus {
                    Section("冲突处理") {
                        Text("服务器上存在更新的版本。请选择处理方式：")
                            .foregroundColor(.orange)
                        Button {
                            Task { await resolveConflict(localWins: true) }
                        } label: {
                            Label("用本地覆盖远端", systemImage: "arrow.up.circle")
                        }
                        Button {
                            Task { await resolveConflict(localWins: false) }
                        } label: {
                            Label("用远端覆盖本地", systemImage: "arrow.down.circle")
                        }
                    }
                }

                if appState.webdavConfig != nil {
                    Section {
                        Button(role: .destructive, action: {
                            isEnabled = false
                            isEditing = false
                            appState.clearWebDAVConfig()
                            resetFormFromConfig()
                            statusMessage = "已关闭同步"
                            statusColor = .secondary
                        }) {
                            Label("移除 WebDAV 配置", systemImage: "trash")
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("WebDAV 同步")
        #if os(iOS)
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 540)
        #endif
        .onAppear(perform: resetFormFromConfig)
    }

    private var formIsValid: Bool {
        guard let url = URL(string: serverURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme != nil,
              !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !password.isEmpty,
              !remoteFilename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return true
    }

    private func makeConfig() -> WebDAVConfig? {
        guard var comps = URLComponents(string: serverURL.trimmingCharacters(in: .whitespacesAndNewlines)) else { return nil }
        if comps.scheme == nil { comps.scheme = "https" }
        guard let url = comps.url else { return nil }
        return WebDAVConfig(
            serverURL: url,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            remoteFilename: remoteFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func resetFormFromConfig() {
        if let cfg = appState.webdavConfig {
            isEnabled = true
            serverURL = cfg.serverURL.absoluteString
            username = cfg.username
            remoteFilename = cfg.remoteFilename
            password = appState.webdavPassword ?? ""
        } else {
            isEnabled = false
            serverURL = ""
            username = ""
            password = ""
            if let url = appState.databaseFileURL {
                remoteFilename = url.lastPathComponent
            } else {
                remoteFilename = "mydb.kdbx"
            }
        }
        statusMessage = ""
        statusColor = .secondary
    }

    private func setStatus(_ msg: String, color: Color) {
        statusMessage = msg
        statusColor = color
    }

    private func testConnection() {
        guard let cfg = makeConfig() else {
            setStatus("配置无效", color: .red)
            return
        }
        isWorking = true
        setStatus("正在连接...", color: .secondary)
        Task {
            do {
                try await WebDAVService.shared.testConnection(config: cfg, password: password)
                await MainActor.run {
                    isWorking = false
                    setStatus("连接成功", color: .green)
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    setStatus(error.localizedDescription, color: .red)
                }
            }
        }
    }

    private func saveAndSync() {
        guard let cfg = makeConfig() else {
            setStatus("配置无效", color: .red)
            return
        }
        isWorking = true
        setStatus("正在保存并上传...", color: .secondary)
        appState.saveWebDAVConfig(config: cfg, password: password)
        Task {
            do {
                try await appState.pushToWebDAV()
                await MainActor.run {
                    isWorking = false
                    setStatus("同步成功", color: .green)
                    isEditing = false
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    setStatus(error.localizedDescription, color: .red)
                }
            }
        }
    }

    private func resolveConflict(localWins: Bool) async {
        isWorking = true
        setStatus(localWins ? "正在上传本地版本..." : "正在下载远端版本...", color: .secondary)
        do {
            if localWins {
                try await appState.forcePushToWebDAV()
            } else {
                try await appState.pullFromWebDAV()
            }
            await MainActor.run {
                isWorking = false
                setStatus("已解决冲突", color: .green)
            }
        } catch {
            await MainActor.run {
                isWorking = false
                setStatus(error.localizedDescription, color: .red)
            }
        }
    }
}

#Preview {
    NavigationStack {
        WebDAVSettingsView()
            .environmentObject(AppState())
            .environmentObject(AutoLockService.shared)
    }
}
