import SwiftUI
import UniformTypeIdentifiers

struct LockView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var autoLockService: AutoLockService

    private enum LockMode: Equatable {
        case list
        case enterPassword(entry: DatabaseReference)
        case createNew
    }

    @State private var mode: LockMode = .list
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var errorMessage = ""
    @State private var isWorking = false
    @State private var showingFilePicker = false
    @State private var showingSavePicker = false
    @State private var showingWebDAVOpen = false
    @State private var pendingSaveContext: PendingSaveContext?
    @State private var pendingWebDAVPick: WebDAVPickedDatabase?
    @State private var saveFilename = "mydb.kdbx"
    @FocusState private var isPasswordFocused: Bool

    private var exportDocument: DataDocument? {
        pendingSaveContext.map { DataDocument(data: $0.exportData) }
    }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Spacer()
                Button { appState.showingHelp = true } label: {
                    Image(systemName: "questionmark.circle")
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)

            Spacer()

            Image(systemName: "lock.shield.fill")
                .font(.system(size: 80))
                .foregroundColor(.green)

            Text("KeePass 密码管理器")
                .font(.title)
                .fontWeight(.medium)

            switch mode {
            case .list:
                recentListView
            case .enterPassword:
                passwordEntryView
            case .createNew:
                createNewView
            }

            Spacer()
        }
        .padding()
        .fileImporter(
            isPresented: $showingFilePicker,
            allowedContentTypes: [UTType(filenameExtension: "kdbx") ?? .data, .json]
        ) { result in
            handleFileImport(result)
        }
        .fileExporter(
            isPresented: $showingSavePicker,
            document: exportDocument,
            contentType: UTType(filenameExtension: "kdbx") ?? .data,
            defaultFilename: saveFilename
        ) { result in
            handleFileExport(result)
        }
        .sheet(isPresented: $showingWebDAVOpen, onDismiss: handleWebDAVDismiss) {
            WebDAVOpenView { picked in
                pendingWebDAVPick = picked
            }
        }
        .onAppear {
            let recents = appState.recentDatabases
            if recents.count == 1, let first = recents.first {
                mode = .enterPassword(entry: first)
            } else {
                mode = .list
            }
            DispatchQueue.main.async { self.isPasswordFocused = true }
        }
        .onChange(of: mode) { _, _ in
            password = ""
            confirmPassword = ""
            errorMessage = ""
            if case .enterPassword = mode {
                DispatchQueue.main.async { self.isPasswordFocused = true }
            }
        }
    }

    // MARK: - List mode

    private var recentListView: some View {
        VStack(spacing: 16) {
            if appState.recentDatabases.isEmpty {
                VStack(spacing: 8) {
                    Text("还没有数据库")
                        .foregroundColor(.secondary)
                    Text("请打开已有数据库或创建新数据库")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(width: 300)
                .padding(.vertical, 20)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(appState.recentDatabases) { entry in
                            recentEntryCard(entry)
                        }
                    }
                    .padding(.horizontal, 4)
                }
                .frame(maxHeight: 320)
            }

            Button(action: { showingFilePicker = true }) {
                Label(hasRememberedDatabase ? "打开其他数据库..." : "打开现有数据库",
                      systemImage: "folder")
                    .frame(width: 300)
                    .padding()
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)

            Button(action: { showingWebDAVOpen = true }) {
                Label("从 WebDAV 打开...", systemImage: "network")
                    .frame(width: 300)
                    .padding()
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)

            Button(action: beginCreateNew) {
                Label("创建新数据库", systemImage: "plus.circle")
                    .frame(width: 300)
                    .padding()
                    .background(Color.blue.opacity(0.8))
                    .foregroundColor(.white)
                    .cornerRadius(10)
            }
            .buttonStyle(.plain)
        }
    }

    private var hasRememberedDatabase: Bool {
        !appState.recentDatabases.isEmpty
    }

    private func recentEntryCard(_ entry: DatabaseReference) -> some View {
        Button {
            selectEntry(entry)
        } label: {
            HStack(spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: "doc.fill")
                        .font(.title2)
                        .foregroundColor(.green)
                    if entry.webdav != nil {
                        Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                            .font(.caption2)
                            .foregroundColor(.blue)
                            .background(Color.white.clipShape(Circle()))
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name)
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Group {
                        if let wd = entry.webdav {
                            if let sync = entry.webdavLastSync {
                                Text("WebDAV · \(sync.formatted(date: .abbreviated, time: .shortened))")
                            } else {
                                Text("WebDAV · 配置了 \(wd.remoteFilename)")
                            }
                        } else {
                            Text("本地")
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            .padding(12)
            .frame(width: 300)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.gray.opacity(0.1))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        #if os(iOS)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                appState.removeRecentDatabase(id: entry.id)
            } label: {
                Label("移除", systemImage: "trash")
            }
        }
        #else
        .contextMenu {
            Button(role: .destructive) {
                appState.removeRecentDatabase(id: entry.id)
            } label: {
                Label("移除此数据库", systemImage: "trash")
            }
        }
        #endif
    }

    // MARK: - Password entry mode

    private var passwordEntryView: some View {
        let entry: DatabaseReference = {
            if case .enterPassword(let e) = mode { return e }
            // Fallback — should not happen since we only show this view in enterPassword mode
            return appState.recentDatabases.first ?? DatabaseReference(
                id: UUID(), name: "", bookmarkData: Data(), webdav: nil,
                webdavLastSync: nil, webdavLastETag: nil, lastUsedAt: Date()
            )
        }()

        return VStack(spacing: 16) {
            Button {
                mode = .list
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("数据库列表")
                }
                .font(.footnote)
                .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .frame(width: 300, alignment: .leading)

            Text(entry.name)
                .font(.headline)
                .lineLimit(1)
                .frame(width: 300)

            if entry.webdav != nil {
                Label("WebDAV 同步", systemImage: "arrow.triangle.2.circlepath")
                    .font(.caption)
                    .foregroundColor(.green)
            }

            SecureField("输入主密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
                .focused($isPasswordFocused)
                .onSubmit { unlockSelectedEntry() }
                .disabled(isWorking)

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .foregroundColor(.red)
                    .font(.caption)
                    .frame(width: 300, alignment: .leading)
            }

            Button(action: unlockSelectedEntry) {
                HStack(spacing: 8) {
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                    }
                    VStack(spacing: 2) {
                        Text("解锁")
                            .fontWeight(.medium)
                        Text(entry.name)
                            .font(.caption)
                            .opacity(0.8)
                            .lineLimit(1)
                    }
                }
                .frame(width: 300)
                .padding()
                .background(Color.green)
                .foregroundColor(.white)
                .cornerRadius(10)
            }
            .buttonStyle(.plain)
            .disabled(password.isEmpty || isWorking)
        }
    }

    private func selectEntry(_ entry: DatabaseReference) {
        errorMessage = ""
        password = ""
        mode = .enterPassword(entry: entry)
    }

    private func unlockSelectedEntry() {
        guard case .enterPassword(let entry) = mode, !password.isEmpty else { return }
        isWorking = true
        errorMessage = ""
        let pass = password
        Task {
            do {
                try await appState.unlock(entry: entry, password: pass)
                await MainActor.run {
                    isWorking = false
                    password = ""
                }
            } catch {
                await MainActor.run {
                    isWorking = false
                    errorMessage = "解锁失败: \(error.localizedDescription)"
                    DatabaseRegistry.shared.stopAccessing(id: entry.id)
                }
            }
        }
    }

    // MARK: - Create new mode

    private var createNewView: some View {
        VStack(spacing: 12) {
            Text("创建新数据库")
                .font(.headline)

            SecureField("设置主密码", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
                .focused($isPasswordFocused)
                .disabled(isWorking)

            SecureField("确认主密码", text: $confirmPassword)
                .textFieldStyle(.roundedBorder)
                .frame(width: 300)
                .disabled(isWorking)

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .foregroundColor(.red)
                    .font(.caption)
                    .frame(width: 300, alignment: .leading)
            }

            if isWorking {
                ProgressView("正在加密数据库...")
                    .progressViewStyle(CircularProgressViewStyle())
            }

            HStack(spacing: 16) {
                Button("取消") {
                    mode = .list
                    password = ""
                    confirmPassword = ""
                    errorMessage = ""
                    isWorking = false
                }
                .frame(width: 140)
                .padding()
                .background(Color.gray.opacity(0.2))
                .cornerRadius(10)
                .disabled(isWorking)

                Button(action: createNewDatabase) {
                    Text("创建")
                        .frame(width: 140)
                        .padding()
                        .background(Color.green)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }
                .disabled(password.isEmpty || password != confirmPassword || isWorking)
            }
        }
    }

    private func beginCreateNew() {
        password = ""
        confirmPassword = ""
        errorMessage = ""
        isWorking = false
        mode = .createNew
    }

    private func createNewDatabase() {
        guard password == confirmPassword else {
            errorMessage = "两次输入的密码不一致"
            return
        }

        isWorking = true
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
                    print("[LockView] Setting pendingSaveContext to trigger save picker")
                    // fileExporter appends the extension based on contentType; pass the
                    // filename without ".kdbx" to avoid "mydb.kdbx.kdbx".
                    self.saveFilename = "mydb"
                    self.pendingSaveContext = .createNew(
                        database: emptyDB,
                        masterPassword: pass,
                        encryptedData: data
                    )
                    self.showingSavePicker = true
                }
            } catch {
                print("[LockView] Encryption error: \(error)")
                DispatchQueue.main.async {
                    self.isWorking = false
                    self.errorMessage = "加密数据库失败: \(error.localizedDescription)"
                }
            }
        }
    }

    // MARK: - File import / export handlers

    private func handleFileImport(_ result: Result<URL, Error>) {
        errorMessage = ""
        if case .success(let url) = result {
            guard let ref = DatabaseRegistry.shared.addLocalDatabase(url: url) else {
                errorMessage = "无法访问所选文件"
                return
            }
            password = ""
            mode = .enterPassword(entry: ref)
        }
    }

    private func handleFileExport(_ result: Result<URL, Error>) {
        isWorking = false
        let context = pendingSaveContext
        pendingSaveContext = nil

        switch result {
        case .success(let url):
            print("[LockView] saved to: \(url.path)")
            guard let ref = DatabaseRegistry.shared.addLocalDatabase(url: url) else {
                errorMessage = "无法保存到所选位置"
                return
            }
            guard let resolvedURL = DatabaseRegistry.shared.resolvedURL(for: ref.id) else {
                errorMessage = "无法访问已保存的文件"
                return
            }

            switch context {
            case .createNew(let db, let masterPwd, _):
                appState.finishUnlockAfterLocalSave(
                    entry: ref, database: db, masterPassword: masterPwd, localURL: resolvedURL
                )
            case .webdavDownload(let pick):
                DatabaseRegistry.shared.saveWebDAV(
                    for: ref.id, config: pick.davConfig, password: pick.davPassword
                )
                DatabaseRegistry.shared.markSyncSuccess(id: ref.id, etag: pick.remoteETag)
                appState.finishUnlockAfterLocalSave(
                    entry: ref, database: pick.database,
                    masterPassword: pick.masterPassword, localURL: resolvedURL
                )
                appState.webdavStatus = .idle
            case .none:
                break
            }
            password = ""
            confirmPassword = ""

        case .failure(let error):
            print("[LockView] save failed: \(error)")
            errorMessage = "保存失败: \(error.localizedDescription)"
        }
    }

    private func handleWebDAVDismiss() {
        if let pick = pendingWebDAVPick {
            // Strip .kdbx from the suggested name to avoid double-extension;
            // fileExporter will append it based on contentType.
            var name = pick.suggestedFilename
            if name.lowercased().hasSuffix(".kdbx") {
                name = String(name.dropLast(5))
            }
            saveFilename = name
            pendingSaveContext = .webdavDownload(pick: pick)
            pendingWebDAVPick = nil
            showingSavePicker = true
        }
    }
}

#Preview {
    LockView()
        .environmentObject(AppState())
        .environmentObject(AutoLockService.shared)
}
