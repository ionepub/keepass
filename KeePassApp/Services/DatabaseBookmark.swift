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

    static func persistBookmark(for url: URL) -> URL? {
        do {
            let bookmarkData = try url.bookmarkData(
                options: creationOptions,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            UserDefaults.standard.set(bookmarkData, forKey: bookmarkKey)
            UserDefaults.standard.set(url.lastPathComponent, forKey: nameKey)

            var isStale = false
            let resolvedURL = try URL(
                resolvingBookmarkData: bookmarkData,
                options: resolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            #if os(macOS)
            _ = resolvedURL.startAccessingSecurityScopedResource()
            #endif
            return resolvedURL
        } catch {
            print("[DatabaseBookmark] Failed to persist bookmark: \(error)")
            return nil
        }
    }

    static func restoreBookmark() -> (url: URL, name: String)? {
        guard let bookmarkData = UserDefaults.standard.data(forKey: bookmarkKey),
              let name = UserDefaults.standard.string(forKey: nameKey) else {
            return nil
        }

        do {
            var isStale = false
            let url = try URL(
                resolvingBookmarkData: bookmarkData,
                options: resolutionOptions,
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )

            if isStale {
                _ = persistBookmark(for: url)
            }

            #if os(macOS)
            guard url.startAccessingSecurityScopedResource() else {
                print("[DatabaseBookmark] Failed to start accessing security scoped resource")
                return nil
            }
            #endif

            return (url, name)
        } catch {
            print("[DatabaseBookmark] Failed to restore bookmark: \(error)")
            clearBookmark()
            return nil
        }
    }

    static func clearBookmark() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
        UserDefaults.standard.removeObject(forKey: nameKey)
    }
}
