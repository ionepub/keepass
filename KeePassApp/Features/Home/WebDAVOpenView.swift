import SwiftUI
import UniformTypeIdentifiers

struct WebDAVPickedDatabase {
    let localURL: URL
    let database: KPXDatabase
    let masterPassword: String
    let davConfig: WebDAVConfig
    let davPassword: String
    let remoteETag: String?
}

struct WebDAVOpenView: View {
    @Environment(\.dismiss) private var dismiss
    var onPick: (WebDAVPickedDatabase) -> Void

    @State private var serverURL = ""
    @State private var username = ""
    @State private var davPassword = ""
    @State private var masterPassword = ""
    @State private var isWorking = false
    @State private var errorMessage = ""
    @State private var files: [WebDAVFileItem] = []
    @State private var connectedConfig: WebDAVConfig?
    @State private var selectedItem: WebDAVFileItem?
    @State private var downloadedData: Data?
    @State private var showDavPassword = false
    @State private var step: Step = .connect

    enum Step {
        case connect
        case listFiles
        case enterMasterPassword
    }

    var body: some View {
        NavigationStack {
            Group {
                switch step {
                case .connect:
                    connectionForm
                case .listFiles:
                    if let cfg = connectedConfig {
                        fileList(config: cfg)
                    }
                case .enterMasterPassword:
                    masterPasswordForm
                }
            }
            .navigationTitle("从 WebDAV 打开")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            // Sheet-style file exporter: write decrypted kdbx data to user-chosen local location.
            .fileExporter(
                isPresented: Binding(
                    get: { pendingSave != nil },
                    set: { if !$0 { pendingSave = nil } }
                ),
                document: pendingSave?.document,
                contentType: .data,
                defaultFilename: pendingSave?.filename ?? "database.kdbx"
            ) { result in
                switch result {
                case .success(let url):
                    guard let save = pendingSave else { return }
                    let picked = WebDAVPickedDatabase(
                        localURL: url,
                        database: save.database,
                        masterPassword: save.masterPassword,
                        davConfig: save.davConfig,
                        davPassword: save.davPassword,
                        remoteETag: save.remoteETag
                    )
                    onPick(picked)
                    pendingSave = nil
                    downloadedETag = nil
                    dismiss()
                case .failure(let error):
                    errorMessage = "保存失败: \(error.localizedDescription)"
                    pendingSave = nil
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 480)
        #endif
    }

    private struct PendingSave {
        let document: DataDocument
        let filename: String
        let database: KPXDatabase
        let masterPassword: String
        let davConfig: WebDAVConfig
        let davPassword: String
        let remoteETag: String?
    }
    @State private var pendingSave: PendingSave?
    @State private var downloadedETag: String?

    // MARK: - Step 1: connect

    private var connectionForm: some View {
        Form {
            Section("服务器信息") {
                HStack(alignment: .center, spacing: 12) {
                    Text("地址").frame(width: 68, alignment: .trailing).foregroundColor(.secondary)
                    TextField("https://dav.example.com/", text: $serverURL)
                        .textFieldStyle(.roundedBorder)
                        .disableAutocorrection(true)
                }
                HStack(alignment: .center, spacing: 12) {
                    Text("用户名").frame(width: 68, alignment: .trailing).foregroundColor(.secondary)
                    TextField("", text: $username)
                        .textFieldStyle(.roundedBorder)
                        .disableAutocorrection(true)
                }
                HStack(alignment: .center, spacing: 12) {
                    Text("密码").frame(width: 68, alignment: .trailing).foregroundColor(.secondary)
                    Group {
                        if showDavPassword {
                            TextField("", text: $davPassword)
                        } else {
                            SecureField("", text: $davPassword)
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    Button { showDavPassword.toggle() } label: {
                        Image(systemName: showDavPassword ? "eye.slash" : "eye").foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !errorMessage.isEmpty {
                Section { Text(errorMessage).foregroundColor(.red).font(.footnote) }
            }

            Section {
                Button(action: connect) {
                    HStack {
                        if isWorking { ProgressView().controlSize(.small).padding(.trailing, 4) }
                        Text("连接")
                    }
                }
                .disabled(isWorking || !formValid)
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .formStyle(.grouped)
    }

    private var formValid: Bool {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil,
              !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !davPassword.isEmpty else { return false }
        return true
    }

    private func connect() {
        guard let cfg = buildConfig() else {
            errorMessage = "请填写有效的服务器地址"
            return
        }
        isWorking = true
        errorMessage = ""
        Task {
            do {
                try await WebDAVService.shared.testConnection(config: cfg, password: davPassword)
                let list = try await WebDAVService.shared.listDatabases(config: cfg, password: davPassword)
                await MainActor.run {
                    isWorking = false
                    connectedConfig = cfg
                    files = list
                    step = .listFiles
                    if list.isEmpty { errorMessage = "服务器上没有找到 .kdbx 文件" }
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func buildConfig() -> WebDAVConfig? {
        let trimmed = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var comps = URLComponents(string: trimmed) else { return nil }
        if comps.scheme == nil { comps.scheme = "https" }
        guard let url = comps.url else { return nil }
        return WebDAVConfig(
            serverURL: url,
            username: username.trimmingCharacters(in: .whitespacesAndNewlines),
            remoteFilename: ""
        )
    }

    // MARK: - Step 2: file list

    @ViewBuilder
    private func fileList(config: WebDAVConfig) -> some View {
        List {
            Section {
                HStack {
                    Text("服务器").foregroundColor(.secondary)
                    Spacer()
                    Text(config.serverURL.absoluteString).foregroundColor(.secondary).lineLimit(1)
                }
                Button {
                    step = .connect
                    connectedConfig = nil
                    files = []
                    errorMessage = ""
                    downloadedData = nil
                    downloadedETag = nil
                    selectedItem = nil
                } label: { Label("返回", systemImage: "chevron.left") }
            }

            if files.isEmpty {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 8) {
                            ProgressView()
                            Text("正在列出文件...").foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 20)
                }
            } else {
                Section("选择数据库文件") {
                    ForEach(files) { file in
                        Button { selectFile(file, config: config) } label: {
                            HStack {
                                Image(systemName: "doc.fill").foregroundColor(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name).foregroundColor(.primary)
                                    HStack(spacing: 8) {
                                        if let size = file.contentLength {
                                            Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                                        }
                                        if let modified = file.lastModified {
                                            Text(modified.formatted(date: .abbreviated, time: .shortened))
                                        }
                                    }
                                    .font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                if isWorking && selectedItem?.href == file.href {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Image(systemName: "chevron.right").foregroundColor(.secondary).font(.footnote)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(isWorking)
                    }
                }
            }

            if !errorMessage.isEmpty {
                Section { Text(errorMessage).foregroundColor(.red).font(.footnote) }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .onAppear {
            guard files.isEmpty else { return }
            Task { await refreshFiles(config: config) }
        }
    }

    private func refreshFiles(config: WebDAVConfig) async {
        do {
            let list = try await WebDAVService.shared.listDatabases(config: config, password: davPassword)
            await MainActor.run {
                files = list
                if list.isEmpty { errorMessage = "服务器上没有找到 .kdbx 文件" }
            }
        } catch {
            await MainActor.run { errorMessage = error.localizedDescription }
        }
    }

    private func selectFile(_ file: WebDAVFileItem, config: WebDAVConfig) {
        isWorking = true
        selectedItem = file
        errorMessage = ""
        Task {
            do {
                let fileURL = try resolveFileURL(file: file, base: config.serverURL)
                let fileCfg = WebDAVConfig(
                    serverURL: fileURL.deletingLastPathComponent(),
                    username: config.username,
                    remoteFilename: fileURL.lastPathComponent
                )
                let downloaded = try await WebDAVService.shared.download(config: fileCfg, password: davPassword)
                await MainActor.run {
                    isWorking = false
                    connectedConfig = fileCfg
                    downloadedData = downloaded.data
                    downloadedETag = downloaded.etag
                    masterPassword = ""
                    step = .enterMasterPassword
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    selectedItem = nil
                    errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func resolveFileURL(file: WebDAVFileItem, base: URL) throws -> URL {
        if let u = URL(string: file.href), u.scheme != nil { return u }
        var baseStr = base.absoluteString
        if !baseStr.hasSuffix("/") { baseStr += "/" }
        var href = file.href
        while href.hasPrefix("/") { href.removeFirst() }
        guard let u = URL(string: baseStr + href) else { throw WebDAVError.invalidResponse(0) }
        return u
    }

    // MARK: - Step 3: master password + save

    private var masterPasswordForm: some View {
        Form {
            Section {
                HStack(alignment: .center, spacing: 12) {
                    Text("主密码").frame(width: 68, alignment: .trailing).foregroundColor(.secondary)
                    SecureField("输入数据库主密码", text: $masterPassword).textFieldStyle(.roundedBorder)
                }
            } header: {
                if let name = selectedItem?.name { Text("文件：\(name)") }
            } footer: {
                Text("此密码用于解密从 WebDAV 下载的数据库文件。解锁后会让你选择本地保存位置，之后可用本地文件直接打开。")
            }

            if !errorMessage.isEmpty {
                Section { Text(errorMessage).foregroundColor(.red).font(.footnote) }
            }

            Section {
                Button(action: decryptAndSave) {
                    HStack {
                        if isWorking { ProgressView().controlSize(.small).padding(.trailing, 4) }
                        Text("解密并保存到本地")
                    }
                }
                .disabled(isWorking || masterPassword.isEmpty)
                .frame(maxWidth: .infinity, alignment: .center)

                Button(action: { step = .listFiles; errorMessage = ""; masterPassword = "" }) {
                    Text("返回文件列表")
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .formStyle(.grouped)
    }

    private func decryptAndSave() {
        guard let data = downloadedData, let cfg = connectedConfig, let item = selectedItem else {
            errorMessage = "没有可解密的数据"
            return
        }
        isWorking = true
        errorMessage = ""
        let pwd = masterPassword
        let etag = downloadedETag
        Task {
            do {
                let db = try await KDBXManager.shared.decryptDatabase(data: data, password: pwd)
                await MainActor.run {
                    isWorking = false
                    let doc = DataDocument(data: data)
                    pendingSave = PendingSave(
                        document: doc,
                        filename: item.name,
                        database: db,
                        masterPassword: pwd,
                        davConfig: cfg,
                        davPassword: davPassword,
                        remoteETag: etag
                    )
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

#Preview {
    WebDAVOpenView { _ in }
}
