import Foundation
import Combine

struct WebDAVConfig: Codable, Equatable {
    let serverURL: URL
    let username: String
    let remoteFilename: String
}

@MainActor
final class WebDAVConfigStore: ObservableObject {
    static let shared = WebDAVConfigStore()

    private let defaults = UserDefaults.standard
    private let configKey = "keepass.webdav.config"
    private let passwordKey = "keepass.webdav.password"
    private let lastSyncKey = "keepass.webdav.lastSync"
    private let lastETagKey = "keepass.webdav.lastETag"

    @Published private(set) var config: WebDAVConfig?
    @Published private(set) var lastSyncDate: Date?

    // Cached in memory so we don't hit Keychain (and trigger permission prompts) on
    // every auto-upload. Cleared via clear() / when the database locks.
    private var cachedPassword: String?

    private init() {
        load()
    }

    var password: String? {
        if let cached = cachedPassword { return cached }
        let p = KeychainService.getString(forKey: passwordKey)
        cachedPassword = p
        return p
    }

    var lastETag: String? {
        get { defaults.string(forKey: lastETagKey) }
        set { defaults.set(newValue, forKey: lastETagKey) }
    }

    func load() {
        guard let data = defaults.data(forKey: configKey),
              let cfg = try? JSONDecoder().decode(WebDAVConfig.self, from: data) else {
            config = nil
            lastSyncDate = nil
            cachedPassword = nil
            return
        }
        config = cfg
        lastSyncDate = defaults.object(forKey: lastSyncKey) as? Date
        // Pre-fetch password into the cache once on load so subsequent reads are free.
        cachedPassword = KeychainService.getString(forKey: passwordKey)
    }

    func save(config: WebDAVConfig, password: String) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        defaults.set(data, forKey: configKey)
        _ = KeychainService.setString(password, forKey: passwordKey)
        cachedPassword = password
        self.config = config
    }

    func clear() {
        defaults.removeObject(forKey: configKey)
        defaults.removeObject(forKey: lastSyncKey)
        defaults.removeObject(forKey: lastETagKey)
        KeychainService.delete(forKey: passwordKey)
        config = nil
        lastSyncDate = nil
        cachedPassword = nil
    }

    /// Drop the in-memory password cache (e.g. on lock) without touching
    /// persisted config. Next `password` access will read Keychain once.
    func invalidateMemoryCache() {
        cachedPassword = nil
    }

    func markSyncSuccess(etag: String?) {
        let now = Date()
        lastSyncDate = now
        defaults.set(now, forKey: lastSyncKey)
        lastETag = etag
    }
}
