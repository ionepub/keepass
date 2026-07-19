import SwiftUI
import Combine

enum WebDAVStatus: Equatable {
    case idle
    case syncing
    case synced(Date)
    case error(String)
    case conflict
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let kind: Kind

    enum Kind { case info, success, error }

    static func == (lhs: ToastMessage, rhs: ToastMessage) -> Bool {
        lhs.id == rhs.id
    }
}

class AppState: ObservableObject {
    @Published var database: KPXDatabase?
    @Published var isLocked = true
    @Published var selectedEntry: KPXEntry?
    @Published var showingAddEntry = false
    @Published var showingEditor: KPXEntry? = nil
    @Published var databaseFileURL: URL?
    @Published var webdavStatus: WebDAVStatus = .idle
    @Published var toast: ToastMessage?
    @Published var showingHelp = false
    var masterPassword: String?
    private var toastDismissTask: Task<Void, Never>?

    private var cancellables = Set<AnyCancellable>()

    var entries: [KPXEntry] {
        database?.entries ?? []
    }

    var allTags: [String] {
        database?.allTags ?? []
    }

    var currentDatabaseReference: DatabaseReference? {
        DatabaseRegistry.shared.activeEntry
    }

    var currentDatabaseName: String? {
        if let active = currentDatabaseReference {
            return active.name
        }
        return database?.metadata.name
    }

    var webdavConfig: WebDAVConfig? {
        DatabaseRegistry.shared.activeWebDAVConfig
    }

    var webdavPassword: String? {
        DatabaseRegistry.shared.activeWebDAVPassword
    }

    var recentDatabases: [DatabaseReference] {
        DatabaseRegistry.shared.entries
    }

    init() {
        $database
            .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            .sink { [weak self] db in
                guard let self = self else { return }
                guard !self.isLocked, let db = db, let url = self.databaseFileURL, let password = self.masterPassword else {
                    return
                }
                print("[AppState] Auto-saving database to \(url.path)")
                Task {
                    do {
                        try await KDBXManager.shared.saveDatabase(db, to: url, password: password)
                        print("[AppState] Auto-save succeeded")
                        await self.autoUploadToWebDAVIfNeeded()
                    } catch {
                        print("[AppState] Auto-save failed: \(error)")
                        await MainActor.run { self.webdavStatus = .error("自动保存失败: \(error.localizedDescription)") }
                    }
                }
            }
            .store(in: &cancellables)

        // Forward registry changes so views reading through appState re-render
        DatabaseRegistry.shared.$entries
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        DatabaseRegistry.shared.$activeID
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    func lockDatabase() {
        DatabaseRegistry.shared.stopAccessingActive()
        DatabaseRegistry.shared.select(id: nil)
        DatabaseRegistry.shared.invalidatePasswordCache()
        database = nil
        databaseFileURL = nil
        isLocked = true
        selectedEntry = nil
        showingAddEntry = false
        showingEditor = nil
        masterPassword = nil
        webdavStatus = .idle
    }

    // MARK: - Unlock

    func unlock(entry: DatabaseReference, password: String) async throws {
        guard let resolvedURL = DatabaseRegistry.shared.resolve(id: entry.id) else {
            throw NSError(
                domain: "KeePassApp",
                code: -1,
                userInfo: [NSLocalizedDescriptionKey: "无法访问数据库文件，可能已被移动或删除"]
            )
        }
        let db = try await KDBXManager.shared.loadDatabase(from: resolvedURL, password: password)
        await MainActor.run {
            DatabaseRegistry.shared.select(id: entry.id)
            DatabaseRegistry.shared.touch(id: entry.id)
            self.databaseFileURL = resolvedURL
            self.masterPassword = password
            self.database = db
            self.isLocked = false
            self.webdavStatus = .idle
            AutoLockService.shared.updateActivity()
        }
        checkForRemoteUpdatesOnUnlock()
    }

    func finishUnlockAfterLocalSave(
        entry: DatabaseReference,
        database: KPXDatabase,
        masterPassword: String,
        localURL: URL
    ) {
        DatabaseRegistry.shared.select(id: entry.id)
        DatabaseRegistry.shared.touch(id: entry.id)
        self.databaseFileURL = localURL
        self.masterPassword = masterPassword
        self.database = database
        self.isLocked = false
        self.webdavStatus = .idle
        AutoLockService.shared.updateActivity()
        checkForRemoteUpdatesOnUnlock()
    }

    func removeRecentDatabase(id: UUID) {
        if DatabaseRegistry.shared.activeID == id {
            lockDatabase()
        }
        DatabaseRegistry.shared.remove(id: id)
    }

    // MARK: - WebDAV

    func saveWebDAVConfig(config: WebDAVConfig, password: String) {
        guard let id = DatabaseRegistry.shared.activeID else { return }
        DatabaseRegistry.shared.saveWebDAV(for: id, config: config, password: password)
        webdavStatus = .idle
        objectWillChange.send()
    }

    func clearWebDAVConfig() {
        guard let id = DatabaseRegistry.shared.activeID else { return }
        DatabaseRegistry.shared.clearWebDAV(for: id)
        webdavStatus = .idle
        objectWillChange.send()
    }

    func pushToWebDAV(overwrite: Bool = false, showToast: Bool = true) async throws {
        guard let config = webdavConfig, let password = webdavPassword else { return }
        await MainActor.run { webdavStatus = .syncing }
        let fileURL: URL
        if let existing = databaseFileURL {
            fileURL = existing
        } else if let activeURL = DatabaseRegistry.shared.activeResolvedURL {
            fileURL = activeURL
        } else {
            await MainActor.run { webdavStatus = .error("本地文件不存在") }
            throw WebDAVError.notFound
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            await MainActor.run { webdavStatus = .error("读取本地文件失败: \(error.localizedDescription)") }
            throw error
        }
        let existingEtag = overwrite ? nil : DatabaseRegistry.shared.activeLastETag()
        do {
            let newEtag = try await WebDAVService.shared.upload(config: config, password: password, data: data, ifMatch: existingEtag, overwrite: overwrite)
            guard !self.isLocked, let activeID = DatabaseRegistry.shared.activeID else { return }
            DatabaseRegistry.shared.markSyncSuccess(id: activeID, etag: newEtag)
            await MainActor.run {
                webdavStatus = .synced(Date())
                if showToast {
                    self.showToast("已同步到云端", kind: .success)
                }
            }
        } catch let error as WebDAVError {
            await MainActor.run {
                switch error {
                case .conflict:
                    webdavStatus = .conflict
                default:
                    webdavStatus = .error(error.localizedDescription)
                }
            }
            throw error
        } catch {
            await MainActor.run { webdavStatus = .error(error.localizedDescription) }
            throw error
        }
    }

    func forcePushToWebDAV() async throws {
        try await pushToWebDAV(overwrite: true)
    }

    func pullFromWebDAV(showToast: Bool = true) async throws {
        guard let config = webdavConfig, let password = webdavPassword else { return }
        guard let fileURL = databaseFileURL ?? DatabaseRegistry.shared.activeResolvedURL,
              let masterPwd = masterPassword else { return }
        await MainActor.run { webdavStatus = .syncing }
        do {
            let downloaded = try await WebDAVService.shared.download(config: config, password: password)
            let db = try await KDBXManager.shared.decryptDatabase(data: downloaded.data, password: masterPwd)
            try downloaded.data.write(to: fileURL, options: .atomic)
            guard !self.isLocked, let activeID = DatabaseRegistry.shared.activeID else { return }
            await MainActor.run {
                self.database = db
                DatabaseRegistry.shared.markSyncSuccess(id: activeID, etag: downloaded.etag)
                self.webdavStatus = .synced(Date())
                if showToast {
                    self.showToast("已从云端同步最新内容", kind: .success)
                }
            }
        } catch {
            await MainActor.run { webdavStatus = .error(error.localizedDescription) }
            throw error
        }
    }

    func autoUploadToWebDAVIfNeeded() async {
        guard !isLocked else { return }
        do {
            try await pushToWebDAV(showToast: true)
        } catch {
            // pushToWebDAV already set webdavStatus
        }
    }

    // MARK: - Toast

    func showToast(_ text: String, kind: ToastMessage.Kind = .info) {
        let msg = ToastMessage(text: text, kind: kind)
        toast = msg
        toastDismissTask?.cancel()
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if !Task.isCancelled, self?.toast?.id == msg.id {
                self?.toast = nil
            }
        }
    }

    // MARK: - Unlock sync

    func checkForRemoteUpdatesOnUnlock() {
        Task { await pullIfRemoteNewer() }
    }

    @discardableResult
    private func pullIfRemoteNewer() async -> Bool {
        guard let config = webdavConfig,
              let password = webdavPassword,
              let fileURL = databaseFileURL ?? DatabaseRegistry.shared.activeResolvedURL,
              let masterPwd = masterPassword else { return false }
        do {
            let meta = try await WebDAVService.shared.fetchMetadata(config: config, password: password)
            guard let remoteEtag = meta.etag else { return false }
            let knownEtag = DatabaseRegistry.shared.activeLastETag()
            if let known = knownEtag, known == remoteEtag { return false }
            let downloaded = try await WebDAVService.shared.download(config: config, password: password)
            let db = try await KDBXManager.shared.decryptDatabase(data: downloaded.data, password: masterPwd)
            try downloaded.data.write(to: fileURL, options: .atomic)
            guard !self.isLocked, let activeID = DatabaseRegistry.shared.activeID else { return false }
            await MainActor.run {
                self.database = db
                DatabaseRegistry.shared.markSyncSuccess(id: activeID, etag: downloaded.etag)
                self.webdavStatus = .synced(Date())
                self.showToast("已从云端同步最新内容", kind: .success)
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            print("[AppState] Background unlock pull skipped: \(error)")
            return false
        }
    }
}

// Helper to access AutoLockService without explicitly passing it in unlock flows.
// Kept as a free reference since AutoLockService is a singleton.
