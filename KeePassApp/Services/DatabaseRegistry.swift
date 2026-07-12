import Foundation
import Combine
import SwiftUI

#if os(macOS)
private let creationOptions: URL.BookmarkCreationOptions = [.withSecurityScope]
private let resolutionOptions: URL.BookmarkResolutionOptions = [.withSecurityScope]
#else
private let creationOptions: URL.BookmarkCreationOptions = []
private let resolutionOptions: URL.BookmarkResolutionOptions = []
#endif

@MainActor
final class DatabaseRegistry: ObservableObject {
    static let shared = DatabaseRegistry()

    @Published private(set) var entries: [DatabaseReference] = []
    @Published private(set) var activeID: UUID?

    static let maxEntries = 6

    private let defaults = UserDefaults.standard
    private let registryKey = "keepass.databases.registry"
    private let passwordKeyPrefix = "keepass.webdav.password."

    // Legacy keys - used only for migration
    private let legacyConfigKey = "keepass.webdav.config"
    private let legacyPasswordKey = "keepass.webdav.password"
    private let legacyLastSyncKey = "keepass.webdav.lastSync"
    private let legacyLastETagKey = "keepass.webdav.lastETag"
    private let legacyBookmarkKey = "LastDatabaseBookmark"
    private let legacyNameKey = "LastDatabaseName"

    private var resolvedURLs: [UUID: URL] = [:]
    private var cachedPasswords: [UUID: String] = [:]

    private init() {
        load()
    }

    // MARK: - Persistence

    private func load() {
        if let data = defaults.data(forKey: registryKey),
           let decoded = try? JSONDecoder().decode([DatabaseReference].self, from: data) {
            entries = decoded.sorted { $0.lastUsedAt > $1.lastUsedAt }
            return
        }
        // First launch: migrate from legacy singleton storage if present
        entries = migrateFromLegacy()
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) {
            defaults.set(data, forKey: registryKey)
        }
    }

    // MARK: - Queries

    var activeEntry: DatabaseReference? {
        guard let id = activeID else { return nil }
        return entry(with: id)
    }

    func entry(with id: UUID) -> DatabaseReference? {
        entries.first { $0.id == id }
    }

    func resolvedURL(for id: UUID) -> URL? {
        if let cached = resolvedURLs[id] { return cached }
        return resolve(id: id)
    }

    var activeResolvedURL: URL? {
        guard let id = activeID else { return nil }
        return resolvedURL(for: id)
    }

    var activeWebDAVConfig: WebDAVConfig? {
        activeEntry?.webdav
    }

    func webdavPassword(for id: UUID) -> String? {
        if let cached = cachedPasswords[id] { return cached }
        let key = passwordKeyPrefix + id.uuidString
        let p = KeychainService.getString(forKey: key)
        cachedPasswords[id] = p
        return p
    }

    var activeWebDAVPassword: String? {
        guard let id = activeID else { return nil }
        return webdavPassword(for: id)
    }

    func activeLastETag() -> String? {
        activeEntry?.webdavLastETag
    }

    func activeLastSyncDate() -> Date? {
        activeEntry?.webdavLastSync
    }

    // MARK: - Mutations

    @discardableResult
    func addLocalDatabase(url: URL, name: String? = nil) -> DatabaseReference? {
        // First try quick duplicate detection against already-resolved entries
        // without creating a fresh bookmark (avoids leaking security access).
        if let match = findExistingEntry(matchingPathOf: url) {
            touch(id: match.id)
            return match
        }

        guard let resolvedWithBookmark = createBookmark(for: url) else {
            return nil
        }
        let resolvedURL = resolvedWithBookmark.url

        // Re-check after resolution in case an unresolved entry matched
        if let match = findExistingEntry(matchingResolvedPath: resolvedURL.path) {
            resolvedURL.stopAccessingSecurityScopedResource()
            touch(id: match.id)
            return match
        }

        let ref = DatabaseReference(
            id: UUID(),
            name: name ?? url.lastPathComponent,
            bookmarkData: resolvedWithBookmark.data,
            webdav: nil,
            webdavLastSync: nil,
            webdavLastETag: nil,
            lastUsedAt: Date()
        )
        entries.insert(ref, at: 0)
        resolvedURLs[ref.id] = resolvedURL
        evictIfNeeded(inserting: ref.id)
        save()
        return ref
    }

    @discardableResult
    func addWebDAVDatabase(
        localURL: URL,
        name: String,
        config: WebDAVConfig,
        password: String,
        etag: String?
    ) -> DatabaseReference? {
        guard let ref = addLocalDatabase(url: localURL, name: name) else { return nil }
        saveWebDAV(for: ref.id, config: config, password: password)
        if let idx = entries.firstIndex(where: { $0.id == ref.id }) {
            entries[idx].webdavLastETag = etag
            entries[idx].webdavLastSync = Date()
        }
        save()
        return ref
    }

    func remove(id: UUID) {
        stopAccessing(id: id)
        let key = passwordKeyPrefix + id.uuidString
        KeychainService.delete(forKey: key)
        cachedPasswords.removeValue(forKey: id)
        entries.removeAll { $0.id == id }
        if activeID == id {
            activeID = nil
        }
        save()
    }

    func select(id: UUID?) {
        guard activeID != id else { return }
        activeID = id
    }

    func touch(id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].lastUsedAt = Date()
        // Move to front
        let entry = entries.remove(at: idx)
        entries.insert(entry, at: 0)
        save()
    }

    func rename(id: UUID, to name: String) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].name = name
        save()
    }

    // MARK: - WebDAV per-entry

    func saveWebDAV(for id: UUID, config: WebDAVConfig, password: String) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].webdav = config
        let key = passwordKeyPrefix + id.uuidString
        _ = KeychainService.setString(password, forKey: key)
        cachedPasswords[id] = password
        save()
    }

    func clearWebDAV(for id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].webdav = nil
        entries[idx].webdavLastSync = nil
        entries[idx].webdavLastETag = nil
        let key = passwordKeyPrefix + id.uuidString
        KeychainService.delete(forKey: key)
        cachedPasswords.removeValue(forKey: id)
        save()
    }

    func markSyncSuccess(id: UUID, etag: String?) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].webdavLastSync = Date()
        entries[idx].webdavLastETag = etag
        save()
    }

    func setLastETag(_ etag: String?, for id: UUID) {
        guard let idx = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[idx].webdavLastETag = etag
        save()
    }

    func invalidatePasswordCache() {
        cachedPasswords = [:]
    }

    // MARK: - Bookmark lifecycle

    func resolve(id: UUID) -> URL? {
        if let cached = resolvedURLs[id] { return cached }
        guard let entry = entry(with: id) else { return nil }
        do {
            var isStale = false
            let resolved = try URL(
                resolvingBookmarkData: entry.bookmarkData,
                options: resolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            if isStale {
                if let refreshed = recreateBookmark(for: resolved, updatingEntryWithID: id) {
                    resolvedURLs[id] = refreshed
                    return refreshed
                }
            }
            guard resolved.startAccessingSecurityScopedResource() else {
                print("[DatabaseRegistry] startAccessing returned false for \(resolved.path)")
                return nil
            }
            resolvedURLs[id] = resolved
            return resolved
        } catch {
            print("[DatabaseRegistry] resolve failed: \(error)")
            return nil
        }
    }

    func stopAccessing(id: UUID) {
        guard let url = resolvedURLs.removeValue(forKey: id) else { return }
        url.stopAccessingSecurityScopedResource()
    }

    func stopAccessingActive() {
        guard let id = activeID else { return }
        stopAccessing(id: id)
    }

    // MARK: - Bookmark helpers

    private func findExistingEntry(matchingPathOf url: URL) -> DatabaseReference? {
        let targetPath = url.path
        // Match against already-resolved entries first
        for entry in entries {
            if let resolved = resolvedURLs[entry.id], resolved.path == targetPath {
                return entry
            }
        }
        return nil
    }

    private func findExistingEntry(matchingResolvedPath path: String) -> DatabaseReference? {
        for entry in entries {
            if let resolved = resolvedURLs[entry.id] ?? resolve(id: entry.id),
               resolved.path == path {
                return entry
            }
        }
        return nil
    }

    private func createBookmark(for url: URL) -> (url: URL, data: Data)? {
        let startedOnInput = url.startAccessingSecurityScopedResource()
        defer {
            if startedOnInput { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let data = try url.bookmarkData(
                options: creationOptions,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            var isStale = false
            let resolved = try URL(
                resolvingBookmarkData: data,
                options: resolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            guard resolved.startAccessingSecurityScopedResource() else {
                print("[DatabaseRegistry] startAccessing failed on new bookmark for \(resolved.path)")
                return nil
            }
            return (resolved, data)
        } catch {
            print("[DatabaseRegistry] createBookmark failed: \(error)")
            return nil
        }
    }

    private func recreateBookmark(for resolvedURL: URL, updatingEntryWithID id: UUID) -> URL? {
        let startedOnInput = resolvedURL.startAccessingSecurityScopedResource()
        defer {
            if startedOnInput { resolvedURL.stopAccessingSecurityScopedResource() }
        }
        do {
            let newData = try resolvedURL.bookmarkData(
                options: creationOptions,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            var isStale = false
            let freshURL = try URL(
                resolvingBookmarkData: newData,
                options: resolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            guard freshURL.startAccessingSecurityScopedResource() else { return nil }
            if let idx = entries.firstIndex(where: { $0.id == id }) {
                entries[idx] = DatabaseReference(
                    id: entries[idx].id,
                    name: entries[idx].name,
                    bookmarkData: newData,
                    webdav: entries[idx].webdav,
                    webdavLastSync: entries[idx].webdavLastSync,
                    webdavLastETag: entries[idx].webdavLastETag,
                    lastUsedAt: entries[idx].lastUsedAt
                )
                save()
            }
            return freshURL
        } catch {
            print("[DatabaseRegistry] recreateBookmark failed: \(error)")
            return nil
        }
    }

    // MARK: - Migration

    private func migrateFromLegacy() -> [DatabaseReference] {
        guard let bookmarkData = defaults.data(forKey: legacyBookmarkKey),
              let name = defaults.string(forKey: legacyNameKey) else {
            return []
        }

        // Resolve the legacy bookmark once to confirm it's usable and start access
        do {
            var stale = false
            let resolved = try URL(
                resolvingBookmarkData: bookmarkData,
                options: resolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
            let finalBookmarkData: Data
            let finalURL: URL
            if stale {
                if let recreated = createBookmark(for: resolved) {
                    finalBookmarkData = recreated.data
                    finalURL = recreated.url
                } else {
                    finalBookmarkData = bookmarkData
                    if resolved.startAccessingSecurityScopedResource() {
                        finalURL = resolved
                    } else {
                        return []
                    }
                }
            } else {
                guard resolved.startAccessingSecurityScopedResource() else { return [] }
                finalBookmarkData = bookmarkData
                finalURL = resolved
            }

            let id = UUID()
            var webdav: WebDAVConfig? = nil
            var webdavLastSync: Date? = nil
            var webdavLastETag: String? = nil

            if let configData = defaults.data(forKey: legacyConfigKey),
               let cfg = try? JSONDecoder().decode(WebDAVConfig.self, from: configData) {
                webdav = cfg
                webdavLastSync = defaults.object(forKey: legacyLastSyncKey) as? Date
                webdavLastETag = defaults.string(forKey: legacyLastETagKey)

                // Move the WebDAV password from the legacy key to the id-keyed key
                if let legacyPwd = KeychainService.getString(forKey: legacyPasswordKey) {
                    let newKey = passwordKeyPrefix + id.uuidString
                    _ = KeychainService.setString(legacyPwd, forKey: newKey)
                }
                KeychainService.delete(forKey: legacyPasswordKey)
            }

            let ref = DatabaseReference(
                id: id,
                name: name,
                bookmarkData: finalBookmarkData,
                webdav: webdav,
                webdavLastSync: webdavLastSync,
                webdavLastETag: webdavLastETag,
                lastUsedAt: Date()
            )
            resolvedURLs[id] = finalURL

            // Clean up legacy UserDefaults keys
            defaults.removeObject(forKey: legacyConfigKey)
            defaults.removeObject(forKey: legacyLastSyncKey)
            defaults.removeObject(forKey: legacyLastETagKey)
            defaults.removeObject(forKey: legacyBookmarkKey)
            defaults.removeObject(forKey: legacyNameKey)

            return [ref]
        } catch {
            print("[DatabaseRegistry] legacy migration failed: \(error)")
            return []
        }
    }

    // MARK: - Eviction

    private func evictIfNeeded(inserting newID: UUID) {
        while entries.count > Self.maxEntries {
            // Find the oldest by lastUsedAt that's not the new entry and not active
            let candidate = entries
                .filter { $0.id != newID && $0.id != activeID }
                .min { $0.lastUsedAt < $1.lastUsedAt }
            guard let toRemove = candidate else {
                // All non-new entries are active (shouldn't happen in practice; allow over-cap)
                break
            }
            let id = toRemove.id
            stopAccessing(id: id)
            let key = passwordKeyPrefix + id.uuidString
            KeychainService.delete(forKey: key)
            cachedPasswords.removeValue(forKey: id)
            entries.removeAll { $0.id == id }
        }
    }
}
