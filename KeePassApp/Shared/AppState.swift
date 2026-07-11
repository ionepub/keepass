import SwiftUI
import Combine

enum WebDAVStatus: Equatable {
    case idle
    case syncing
    case synced(Date)
    case error(String)
    case conflict
}

class AppState: ObservableObject {
    @Published var database: KPXDatabase?
    @Published var isLocked = true
    @Published var selectedEntry: KPXEntry?
    @Published var showingAddEntry = false
    @Published var showingEditor: KPXEntry? = nil
    @Published var databaseFileURL: URL?
    @Published var webdavStatus: WebDAVStatus = .idle
    var masterPassword: String?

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

    func pushToWebDAV() async throws {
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
        let existingEtag = WebDAVConfigStore.shared.lastETag
        do {
            let newEtag = try await WebDAVService.shared.upload(config: config, password: password, data: data, ifMatch: existingEtag)
            WebDAVConfigStore.shared.markSyncSuccess(etag: newEtag)
            await MainActor.run { webdavStatus = .synced(Date()) }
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
        // Upload without If-Match (overwrites remote).
        WebDAVConfigStore.shared.lastETag = nil
        try await pushToWebDAV()
    }

    func pullFromWebDAV() async throws {
        guard let config = webdavConfig, let password = webdavPassword else { return }
        guard let fileURL = databaseFileURL, let masterPwd = masterPassword else { return }
        await MainActor.run { webdavStatus = .syncing }
        do {
            let remoteData = try await WebDAVService.shared.download(config: config, password: password)
            let db = try await KDBXManager.shared.decryptDatabase(data: remoteData, password: masterPwd)
            try remoteData.write(to: fileURL, options: .atomic)
            await MainActor.run {
                self.database = db
                WebDAVConfigStore.shared.markSyncSuccess(etag: WebDAVConfigStore.shared.lastETag)
                self.webdavStatus = .synced(Date())
            }
        } catch {
            await MainActor.run { webdavStatus = .error(error.localizedDescription) }
            throw error
        }
    }

    /// Called after successful auto-save. Uploads to WebDAV if configured, using last known ETag.
    private func autoUploadToWebDAVIfNeeded() async {
        guard let config = webdavConfig, let password = webdavPassword, let url = databaseFileURL else { return }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            print("[AppState] WebDAV auto-upload: failed to read local file: \(error)")
            return
        }
        let existingEtag = WebDAVConfigStore.shared.lastETag
        do {
            let newEtag = try await WebDAVService.shared.upload(config: config, password: password, data: data, ifMatch: existingEtag)
            WebDAVConfigStore.shared.markSyncSuccess(etag: newEtag)
            await MainActor.run { webdavStatus = .synced(Date()) }
        } catch let error as WebDAVError {
            switch error {
            case .conflict:
                await MainActor.run { webdavStatus = .conflict }
            default:
                print("[AppState] WebDAV auto-upload failed: \(error)")
                await MainActor.run { webdavStatus = .error(error.localizedDescription) }
            }
        } catch {
            print("[AppState] WebDAV auto-upload failed: \(error)")
            await MainActor.run { webdavStatus = .error(error.localizedDescription) }
        }
    }
}
