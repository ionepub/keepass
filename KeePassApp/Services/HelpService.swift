import Foundation

struct HelpContent: Sendable {
    let markdown: String
    let lastUpdated: Date?
    let source: ContentSource
}

enum ContentSource: Sendable {
    case bundled
    case cached
    case remote
}

nonisolated final class HelpService {
    static let shared = HelpService()

    static let remoteFAQURL = URL(string: "https://raw.githubusercontent.com/ionepub/keepass/main/docs/faq.md")!
    static let cacheCheckInterval: TimeInterval = 24 * 60 * 60

    private static let lastCheckKey = "HelpService.lastCheckDate"
    private static let cachedETagKey = "HelpService.cachedETag"
    private static let cachedDateKey = "HelpService.cachedContentDate"
    private static let cachedFilename = "faq-cached.md"

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    // MARK: - Public API

    func bundledMarkdown() -> String {
        let possiblePaths = [
            Bundle.main.url(forResource: "Resources/faq.bundle", withExtension: "md"),
            Bundle.main.url(forResource: "faq.bundle", withExtension: "md")
        ].compactMap { $0 }

        guard let url = possiblePaths.first,
              let data = try? Data(contentsOf: url),
              let str = String(data: data, encoding: .utf8),
              !str.isEmpty else {
            print("[Help] faq.bundle.md not found, using fallback")
            return Self.fallbackMarkdown
        }
        return str
    }

    func loadContent() async -> HelpContent {
        if let cached = loadCachedContent() {
            Task.detached(priority: .background) { [self] in
                _ = await fetchRemoteIfNeeded(force: false)
            }
            return cached
        }

        let bundled = HelpContent(
            markdown: bundledMarkdown(),
            lastUpdated: nil,
            source: .bundled
        )

        Task.detached(priority: .background) { [self] in
            _ = await fetchRemoteIfNeeded(force: true)
        }

        return bundled
    }

    @discardableResult
    func fetchRemoteIfNeeded(force: Bool = false) async -> HelpContent? {
        let defaults = UserDefaults.standard
        let now = Date()

        if !force {
            let lastCheck = defaults.object(forKey: Self.lastCheckKey) as? Date ?? .distantPast
            guard now.timeIntervalSince(lastCheck) >= Self.cacheCheckInterval else {
                return nil
            }
        }

        var request = URLRequest(url: Self.remoteFAQURL)
        request.httpMethod = "GET"
        if let etag = defaults.string(forKey: Self.cachedETagKey) {
            request.setValue("\"\(etag)\"", forHTTPHeaderField: "If-None-Match")
        }

        do {
            let (data, response) = try await session.data(for: request)
            defaults.set(now, forKey: Self.lastCheckKey)

            guard let httpResponse = response as? HTTPURLResponse else {
                return nil
            }

            if httpResponse.statusCode == 304 {
                return nil
            }

            guard httpResponse.statusCode == 200 else {
                return nil
            }

            guard let markdown = String(data: data, encoding: .utf8), !markdown.isEmpty else {
                return nil
            }

            var etag: String? = nil
            if let etagHeader = httpResponse.value(forHTTPHeaderField: "ETag") {
                etag = etagHeader.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            }

            let fetchDate = Date()
            try saveToCache(markdown: markdown, etag: etag, date: fetchDate)

            return HelpContent(markdown: markdown, lastUpdated: fetchDate, source: .remote)
        } catch {
            return nil
        }
    }

    // MARK: - Cache management

    private func loadCachedContent() -> HelpContent? {
        let url = cacheFileURL()
        guard let data = try? Data(contentsOf: url),
              let markdown = String(data: data, encoding: .utf8),
              !markdown.isEmpty else {
            return nil
        }
        let date = UserDefaults.standard.object(forKey: Self.cachedDateKey) as? Date
        return HelpContent(markdown: markdown, lastUpdated: date, source: .cached)
    }

    private func saveToCache(markdown: String, etag: String?, date: Date) throws {
        let url = cacheFileURL()
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let data = markdown.data(using: .utf8) else {
            return
        }
        try data.write(to: url, options: .atomic)

        let defaults = UserDefaults.standard
        defaults.set(date, forKey: Self.cachedDateKey)
        if let etag {
            defaults.set(etag, forKey: Self.cachedETagKey)
        }
    }

    private func cacheFileURL() -> URL {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        return base.appendingPathComponent("KeePassApp", isDirectory: true)
            .appendingPathComponent(Self.cachedFilename)
    }

    // MARK: - Fallback

    private static let fallbackMarkdown = """
    # KeePassApp 使用帮助

    帮助内容加载失败，请检查网络后点击刷新按钮重试。
    """
}
