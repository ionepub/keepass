import SwiftUI
import UniformTypeIdentifiers

struct LockView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var autoLockService: AutoLockService
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var showingFilePicker = false
    @State private var showingSavePicker = false
    @State private var isCreatingNew = false
    @State private var errorMessage = ""
    @State private var pendingExportData: Data?
    @State private var isEncrypting = false
    @State private var lastBookmarkedURL: URL?
    @State private var lastBookmarkedName: String?
    @State private var showingWebDAVOpen = false
    @FocusState private var isPasswordFocused: Bool

    private var exportDocument: DataDocument? {
        pendingExportData.map { DataDocument(data: $0) }
    }

    private var hasRememberedDatabase: Bool {
        lastBookmarkedURL != nil
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "lock.shield.fill")
                .font(.system(size: 80))
                .foregroundColor(.green)

            Text("KeePass 密码管理器")
                .font(.title)
                .fontWeight(.medium)

            if isCreatingNew {
                createNewView
            } else {
                unlockView
            }

            Spacer()
        }
        .padding()
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [UTType(filenameExtension: "kdbx") ?? .data, .json]
        ) { result in
            errorMessage = ""
            if case .success(let url) = result {
                loadDatabase(from: url, persistBookmark: true)
            }
        }
        .fileExporter(
            isPresented: $showingSavePicker,
            document: exportDocument,
            contentType: UTType(filenameExtension: "kdbx") ?? .data,
            defaultFilename: "mydb.kdbx"
        ) { result in
            isEncrypting = false
            pendingExportData = nil
            switch result {
            case .success(let url):
                print("[LockView] saved to: \(url.path)")
                let resolvedURL: URL
                if let bookmarked = DatabaseBookmark.persistBookmark(for: url) {
                    lastBookmarkedURL = bookmarked
                    lastBookmarkedName = url.lastPathComponent
                    resolvedURL = bookmarked
                } else {
                    resolvedURL = url
                }
                appState.databaseFileURL = resolvedURL
                appState.masterPassword = password
                appState.isLocked = false
                autoLockService.updateActivity()
                password = ""
                confirmPassword = ""
            case .failure(let error):
                print("[LockView] save failed: \(error)")
                errorMessage = "保存失败: \(error.localizedDescription)"
            }
        }
        .onAppear {
            restoreBookmark()
            isPasswordFocused = true
        }
        .onChange(of: pendingExportData) { _, newValue in
            if newValue != nil {
                showingSavePicker = true
            }
        }
        .sheet(isPresented: $showingWebDAVOpen) {
            WebDAVOpenView { picked in
                handleWebDAVPick(picked)
            }
        }
    }

    private func handleWebDAVPick(_ picked: WebDAVPickedDatabase) {
        // fileExporter already saved data to picked.localURL. Persist a bookmark and unlock.
        let resolvedURL: URL
        if let bookmarked = DatabaseBookmark.persistBookmark(for: picked.localURL) {
            lastBookmarkedURL = bookmarked
            lastBookmarkedName = picked.localURL.lastPathComponent
            resolvedURL = bookmarked
        } else {
            resolvedURL = picked.localURL
            lastBookmarkedURL = picked.localURL
            lastBookmarkedName = picked.localURL.lastPathComponent
        }
        // Save WebDAV config for future sync
        WebDAVConfigStore.shared.save(config: picked.davConfig, password: picked.davPassword)
        // Record the ETag from our initial download so the first upload sends
        // If-Match and detects concurrent edits from other devices.
        WebDAVConfigStore.shared.markSyncSuccess(etag: picked.remoteETag)
        appState.masterPassword = picked.masterPassword
        appState.database = picked.database
        appState.databaseFileURL = resolvedURL
        appState.isLocked = false
        appState.webdavStatus = .idle
        autoLockService.updateActivity()
        password = ""
        confirmPassword = ""
        // We just downloaded from WebDAV, so no need to pull again; but kick
        // off a background HEAD check in case the file changed between listing
        // and our download (race window is tiny — harmless if it matches).
        appState.checkForRemoteUpdatesOnUnlock()
    }

    private var unlockView: some View {
        VStack(spacing: 16) {
            SecureField("输入主密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
                .focused($isPasswordFocused)
                .onSubmit {
                    if hasRememberedDatabase {
                        unlockWithSavedURL()
                    }
                }

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .foregroundColor(.red)
                    .font(.caption)
                    .frame(width: 300)
            }

            if hasRememberedDatabase, let name = lastBookmarkedName {
                Button(action: unlockWithSavedURL) {
                    VStack(spacing: 4) {
                        Text("解锁")
                            .fontWeight(.medium)
                        Text(name)
                            .font(.caption)
                            .opacity(0.8)
                    }
                    .frame(width: 300)
                    .padding()
                    .background(Color.green)
                    .foregroundColor(.white)
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
                .disabled(password.isEmpty)
            }

            Button(action: { showingFilePicker = true }) {
                Text(hasRememberedDatabase ? "打开其他数据库..." : "打开现有数据库")
                    .frame(width: 300)
                    .padding()
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)

            Button(action: {
                isCreatingNew = true
                password = ""
                confirmPassword = ""
                errorMessage = ""
            }) {
                Text("创建新数据库")
                    .frame(width: 300)
                    .padding()
                    .background(Color.blue.opacity(0.8))
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)

            Button(action: { showingWebDAVOpen = true }) {
                Text("从 WebDAV 打开...")
                    .frame(width: 300)
                    .padding()
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)
        }
    }

    private var createNewView: some View {
        VStack(spacing: 12) {
            Text("创建新数据库")
                .font(.headline)

            SecureField("设置主密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
                .focused($isPasswordFocused)
                .disabled(isEncrypting)

            SecureField("确认主密码", text: $confirmPassword)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
                .disabled(isEncrypting)

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .foregroundColor(.red)
                    .font(.caption)
            }

            if isEncrypting {
                ProgressView("正在加密数据库...")
                    .progressViewStyle(CircularProgressViewStyle())
            }

            HStack(spacing: 16) {
                Button("取消") {
                    isCreatingNew = false
                    password = ""
                    confirmPassword = ""
                    errorMessage = ""
                    isEncrypting = false
                }
                .frame(width: 140)
                .padding()
                .background(Color.gray.opacity(0.2))
                .cornerRadius(10)
                .disabled(isEncrypting)

                Button(action: createNewDatabase) {
                    Text("创建")
                        .frame(width: 140)
                        .padding()
                        .background(Color.green)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .disabled(password.isEmpty || password != confirmPassword || isEncrypting)
            }
        }
    }

    private func restoreBookmark() {
        if let (url, name) = DatabaseBookmark.restoreBookmark() {
            lastBookmarkedURL = url
            lastBookmarkedName = name
        }
    }

    private func unlockWithSavedURL() {
        guard let url = lastBookmarkedURL, !password.isEmpty else { return }
        // URL already has security-scoped access started from restoreBookmark().
        loadDatabase(from: url, persistBookmark: false)
    }

    private func createNewDatabase() {
        guard password == confirmPassword else {
            errorMessage = "两次输入的密码不一致"
            return
        }

        isEncrypting = true
        errorMessage = ""

        let emptyDB = KPXDatabase(
            entries: [],
            groups: [],
            metadata: KPXMetadata(
                name: "我的密码库",
                description: "KeePass 密码数据库",
                generator: "KeePassApp",
                databaseName: "mydb.kdbx"
            )
        )

        let pass = password
        print("[LockView] Starting encryption in background...")

        DispatchQueue.global(qos: .userInitiated).async {
            print("[LockView] Background thread started")
            do {
                let data = try KDBXManager.shared.encryptDatabaseSync(database: emptyDB, password: pass)
                print("[LockView] Encryption done, size=\(data.count)")

                DispatchQueue.main.async {
                    print("[LockView] Setting pendingExportData to trigger save picker")
                    self.appState.database = emptyDB
                    self.pendingExportData = data
                }
            } catch {
                print("[LockView] Encryption error: \(error)")
                DispatchQueue.main.async {
                    self.isEncrypting = false
                    self.errorMessage = "加密数据库失败: \(error.localizedDescription)"
                }
            }
        }
    }

    private func loadDatabase(from url: URL, persistBookmark shouldPersist: Bool) {
        guard !password.isEmpty else {
            errorMessage = "请输入密码"
            return
        }

        let pass = password
        errorMessage = ""

        // Ensure security-scoped access is started BEFORE reading the file.
        // - For unlock-with-saved-URL: access was already started by restoreBookmark().
        // - For fileImporter-picked URL: persist a fresh bookmark (which also calls
        //   startAccessing on the resolved URL) so access survives app restarts.
        let resolvedURL: URL
        let resolvedName: String
        if shouldPersist {
            if let bookmarked = DatabaseBookmark.persistBookmark(for: url) {
                resolvedURL = bookmarked
            } else if url.startAccessingSecurityScopedResource() {
                resolvedURL = url
            } else {
                resolvedURL = url
            }
            resolvedName = url.lastPathComponent
        } else {
            resolvedURL = url
            resolvedName = lastBookmarkedName ?? url.lastPathComponent
        }

        Task {
            do {
                let db = try await KDBXManager.shared.loadDatabase(from: resolvedURL, password: pass)
                lastBookmarkedURL = resolvedURL
                lastBookmarkedName = resolvedName
                await MainActor.run {
                    appState.masterPassword = pass
                    appState.database = db
                    appState.databaseFileURL = resolvedURL
                    appState.isLocked = false
                    autoLockService.updateActivity()
                    password = ""
                    appState.checkForRemoteUpdatesOnUnlock()
                }
            } catch {
                // If we started access for this attempt, balance it on failure.
                if shouldPersist {
                    DatabaseBookmark.stopAccessing(resolvedURL)
                }
                await MainActor.run {
                    errorMessage = "加载失败: \(error.localizedDescription)"
                }
            }
        }
    }
}

#Preview {
    LockView()
        .environmentObject(AppState())
        .environmentObject(AutoLockService.shared)
}
