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
    var masterPassword: String?
    private var toastDismissTask: Task<Void, Never>?

    private var cancellables = Set<AnyCancellable>()

    var entries: [KPXEntry] {
        database?.entries ?? []
    }

    var allTags: [String] {
        database?.allTags ?? []
    }

    var webdavConfig: WebDAVConfig? {
        WebDAVConfigStore.shared.config
    }

    var webdavPassword: String? {
        WebDAVConfigStore.shared.password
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
    }

    func lockDatabase() {
        if let url = databaseFileURL {
            DatabaseBookmark.stopAccessing(url)
        }
        database = nil
        databaseFileURL = nil
        isLocked = true
        selectedEntry = nil
        showingAddEntry = false
        showingEditor = nil
        masterPassword = nil
        webdavStatus = .idle
        // Clear the cached WebDAV password from memory while locked; we'll
        // re-read from Keychain (one hit) on the next post-unlock upload.
        WebDAVConfigStore.shared.invalidateMemoryCache()
    }

    // MARK: - WebDAV

    func saveWebDAVConfig(config: WebDAVConfig, password: String) {
        WebDAVConfigStore.shared.save(config: config, password: password)
        webdavStatus = .idle
        objectWillChange.send()
    }

    func clearWebDAVConfig() {
        WebDAVConfigStore.shared.clear()
        webdavStatus = .idle
        objectWillChange.send()
    }

    func pushToWebDAV(overwrite: Bool = false, showToast: Bool = true) async throws {
        guard let config = webdavConfig, let password = webdavPassword else { return }
        await MainActor.run { webdavStatus = .syncing }
        guard let fileURL = databaseFileURL else {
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
        let existingEtag = overwrite ? nil : WebDAVConfigStore.shared.lastETag
        do {
            let newEtag = try await WebDAVService.shared.upload(config: config, password: password, data: data, ifMatch: existingEtag, overwrite: overwrite)
            WebDAVConfigStore.shared.markSyncSuccess(etag: newEtag)
            await MainActor.run {
                webdavStatus = .synced(Date())
                if showToast {
                    self.showToast("已同步到云端", kind: .success)
                }
            }
        } catch let error as WebDAVError {
            switch error {
            case .conflict:
                await MainActor.run { webdavStatus = .conflict }
            default:
                await MainActor.run { webdavStatus = .error(error.localizedDescription) }
            }
            throw error
        } catch {
            await MainActor.run { webdavStatus = .error(error.localizedDescription) }
            throw error
        }
    }

    func forcePushToWebDAV() async throws {
        // Upload without If-Match (overwrites remote unconditionally).
        try await pushToWebDAV(overwrite: true)
    }

    func pullFromWebDAV(showToast: Bool = true) async throws {
        guard let config = webdavConfig, let password = webdavPassword else { return }
        guard let fileURL = databaseFileURL, let masterPwd = masterPassword else { return }
        await MainActor.run { webdavStatus = .syncing }
        do {
            let downloaded = try await WebDAVService.shared.download(config: config, password: password)
            let db = try await KDBXManager.shared.decryptDatabase(data: downloaded.data, password: masterPwd)
            try downloaded.data.write(to: fileURL, options: .atomic)
            await MainActor.run {
                self.database = db
                WebDAVConfigStore.shared.markSyncSuccess(etag: downloaded.etag)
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

    /// Called after successful auto-save. Uploads to WebDAV if configured, using last known ETag.
    private func autoUploadToWebDAVIfNeeded() async {
        do {
            try await pushToWebDAV(showToast: true)
        } catch {
            // pushToWebDAV already set webdavStatus; nothing else to do.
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

    /// Fire-and-forget check called after unlock. Silently pulls the remote if
    /// the server has a newer version than our last-seen ETag. Shows a toast on
    /// success; silently ignores network/auth errors (user didn't ask to sync).
    func checkForRemoteUpdatesOnUnlock() {
        Task { await pullIfRemoteNewer() }
    }

    @discardableResult
    private func pullIfRemoteNewer() async -> Bool {
        guard let config = webdavConfig,
              let password = webdavPassword,
              let fileURL = databaseFileURL,
              let masterPwd = masterPassword else { return false }
        do {
            let meta = try await WebDAVService.shared.fetchMetadata(config: config, password: password)
            // If server doesn't expose ETag we can't do a cheap change check — skip
            // to avoid re-downloading on every unlock.
            guard let remoteEtag = meta.etag else { return false }
            let knownEtag = WebDAVConfigStore.shared.lastETag
            if let known = knownEtag, known == remoteEtag { return false }
            // Otherwise download the new version.
            let downloaded = try await WebDAVService.shared.download(config: config, password: password)
            let db = try await KDBXManager.shared.decryptDatabase(data: downloaded.data, password: masterPwd)
            try downloaded.data.write(to: fileURL, options: .atomic)
            await MainActor.run {
                self.database = db
                WebDAVConfigStore.shared.markSyncSuccess(etag: downloaded.etag)
                self.webdavStatus = .synced(Date())
                self.showToast("已从云端同步最新内容", kind: .success)
            }
            return true
        } catch is CancellationError {
            return false
        } catch {
            // Silent on network/auth errors — user didn't explicitly request sync.
            print("[AppState] Background unlock pull skipped: \(error)")
            return false
        }
    }
}
