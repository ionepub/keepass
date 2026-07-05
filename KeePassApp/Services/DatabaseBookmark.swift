import Foundation

enum DatabaseBookmark {
    private static let bookmarkKey = "LastDatabaseBookmark"
    private static let nameKey = "LastDatabaseName"

    #if os(macOS)
    private static let creationOptions: URL.BookmarkCreationOptions = [.withSecurityScope]
    private static let resolutionOptions: URL.BookmarkResolutionOptions = [.withSecurityScope]
    #else
    private static let creationOptions: URL.BookmarkCreationOptions = []
    private static let resolutionOptions: URL.BookmarkResolutionOptions = []
    #endif

    /// Persist a bookmark for `url` and return a resolved URL that already has
    /// security-scoped access started (caller balances with `stopAccessing` on lock).
    /// The caller does NOT need to have started access on `url` beforehand.
    static func persistBookmark(for url: URL) -> URL? {
        // Ensure access is started on the incoming URL before we can create bookmark data.
        let startedOnInput = url.startAccessingSecurityScopedResource()
        defer {
            if startedOnInput { url.stopAccessingSecurityScopedResource() }
        }
        do {
            let bookmarkData = try url.bookmarkData(
                options: creationOptions,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            UserDefaults.standard.set(bookmarkData, forKey: bookmarkKey)
            UserDefaults.standard.set(url.lastPathComponent, forKey: nameKey)

            var isStale = false
            let resolved = try URL(
                resolvingBookmarkData: bookmarkData,
                options: resolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            guard resolved.startAccessingSecurityScopedResource() else {
                print("[DatabaseBookmark] startAccessing returned false for \(resolved.path)")
                return nil
            }
            return resolved
        } catch {
            print("[DatabaseBookmark] persist failed: \(error)")
            return nil
        }
    }

    /// Returns a resolved URL with security-scoped access already started.
    static func restoreBookmark() -> (url: URL, name: String)? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey),
              let name = UserDefaults.standard.string(forKey: nameKey) else {
            return nil
        }
        do {
            var stale = false
            let resolved = try URL(
                resolvingBookmarkData: data,
                options: resolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
            if stale {
                // persistBookmark re-creates the bookmark and returns a fresh URL
                // with access already started; it also balances the input URL access.
                if let refreshed = persistBookmark(for: resolved) {
                    return (refreshed, name)
                }
            }
            guard resolved.startAccessingSecurityScopedResource() else {
                print("[DatabaseBookmark] startAccessing failed for \(resolved.path)")
                return nil
            }
            return (resolved, name)
        } catch {
            print("[DatabaseBookmark] restore failed: \(error)")
            clearBookmark()
            return nil
        }
    }

    static func stopAccessing(_ url: URL) {
        url.stopAccessingSecurityScopedResource()
    }

    static func clearBookmark() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: nameKey)
    }
}
