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

    private init() {
        load()
    }

    var password: String? {
        KeychainService.getString(forKey: passwordKey)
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
            return
        }
        config = cfg
        lastSyncDate = defaults.object(forKey: lastSyncKey) as? Date
    }

    func save(config: WebDAVConfig, password: String) {
        guard let data = try? JSONEncoder().encode(config) else { return }
        defaults.set(data, forKey: configKey)
        _ = KeychainService.setString(password, forKey: passwordKey)
        self.config = config
    }

    func clear() {
        defaults.removeObject(forKey: configKey)
        defaults.removeObject(forKey: lastSyncKey)
        defaults.removeObject(forKey: lastETagKey)
        KeychainService.delete(forKey: passwordKey)
        config = nil
        lastSyncDate = nil
    }

    func markSyncSuccess(etag: String?) {
        let now = Date()
        lastSyncDate = now
        defaults.set(now, forKey: lastSyncKey)
        lastETag = etag
    }
}
