import Foundation

enum WebDAVError: Error, LocalizedError {
    case unauthorized
    case notFound
    case conflict
    case invalidResponse(Int)
    case parseError
    case cancelled
    case network(Error)

    var errorDescription: String? {
        switch self {
        case .unauthorized: return "认证失败，请检查用户名和密码"
        case .notFound: return "服务器上未找到该文件或目录"
        case .conflict: return "服务器上存在新版本，请先同步"
        case .invalidResponse(let code): return "服务器响应异常 (HTTP \(code))"
        case .parseError: return "无法解析服务器响应"
        case .cancelled: return "请求已取消"
        case .network(let err): return "网络错误: \(err.localizedDescription)"
        }
    }
}

struct WebDAVFileItem: Identifiable, Hashable {
    let id = UUID()
    let href: String
    let displayName: String
    let contentLength: Int64?
    let lastModified: Date?
    let etag: String?

    var name: String {
        displayName.isEmpty ? (href.components(separatedBy: "/").last(where: { !$0.isEmpty }) ?? href) : displayName
    }
}

nonisolated final class WebDAVService {
    static let shared = WebDAVService()
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        session = URLSession(configuration: config)
    }

    // MARK: - Public API

    func testConnection(config: WebDAVConfig, password: String) async throws {
        let url = config.serverURL
        var request = makeRequest(url: url, method: "PROPFIND", config: config, password: password)
        request.setValue("0", forHTTPHeaderField: "Depth")
        request.setValue("application/xml", forHTTPHeaderField: "Content-Type")
        request.httpBody = WebDAVPropfindParser.propfindBody.data(using: .utf8)

        let (_, response) = try await perform(request)
        guard (200...299).contains(response.statusCode) else {
            throw mapStatus(response.statusCode)
        }
    }

    func listDatabases(config: WebDAVConfig, password: String) async throws -> [WebDAVFileItem] {
        let url = config.serverURL
        // Depth: 1 lists immediate children (widest compatibility). Many WebDAV
        // servers (坚果云 in particular) either reject or hang on Depth: infinity.
        let items = try await propfindList(url: url, depth: "1", config: config, password: password)
        let basePath = url.path.hasSuffix("/") ? url.path : url.path + "/"
        return items.filter { item in
            let n = item.name.lowercased()
            guard n.hasSuffix(".kdbx") else { return false }
            let href = item.href.hasPrefix("/") ? item.href : "/" + item.href
            return href != basePath
        }
    }

    private func propfindList(url: URL, depth: String, config: WebDAVConfig, password: String) async throws -> [WebDAVFileItem] {
        var request = makeRequest(url: url, method: "PROPFIND", config: config, password: password)
        request.setValue(depth, forHTTPHeaderField: "Depth")
        request.setValue("application/xml", forHTTPHeaderField: "Content-Type")
        request.httpBody = WebDAVPropfindParser.propfindBody.data(using: .utf8)
        print("[WebDAV] PROPFIND \(depth) \(url.absoluteString)")
        let (data, response) = try await perform(request)
        guard response.statusCode == 207 || response.statusCode == 200 else {
            throw mapStatus(response.statusCode)
        }
        return WebDAVPropfindParser.parse(data: data)
    }

    func fetchMetadata(config: WebDAVConfig, password: String) async throws -> (etag: String?, lastModified: Date?) {
        let url = try remoteFileURL(config: config)
        let request = makeRequest(url: url, method: "HEAD", config: config, password: password)
        let (_, response) = try await perform(request)
        if response.statusCode == 404 { throw WebDAVError.notFound }
        guard (200...299).contains(response.statusCode) else {
            throw mapStatus(response.statusCode)
        }
        return (etag: response.etag, lastModified: response.lastModified)
    }

    func download(config: WebDAVConfig, password: String) async throws -> (data: Data, etag: String?) {
        let url = try remoteFileURL(config: config)
        print("[WebDAV] GET \(url.absoluteString)  (serverURL=\(config.serverURL.absoluteString), remoteFilename=\(config.remoteFilename))")
        let request = makeRequest(url: url, method: "GET", config: config, password: password)
        let (data, response) = try await perform(request)
        if response.statusCode == 404 { throw WebDAVError.notFound }
        guard (200...299).contains(response.statusCode) else {
            throw mapStatus(response.statusCode)
        }
        return (data, response.etag)
    }

    func downloadItem(href: String, config: WebDAVConfig, password: String) async throws -> Data {
        guard let url = resolvedURL(href: href, base: config.serverURL) else {
            throw WebDAVError.invalidResponse(0)
        }
        let request = makeRequest(url: url, method: "GET", config: config, password: password)
        let (data, response) = try await perform(request)
        guard (200...299).contains(response.statusCode) else {
            throw mapStatus(response.statusCode)
        }
        return data
    }

    func upload(config: WebDAVConfig, password: String, data: Data, ifMatch: String?, overwrite: Bool = false) async throws -> String? {
        let url = try remoteFileURL(config: config)
        try await ensureParentCollections(for: config, password: password)
        var request = makeRequest(url: url, method: "PUT", config: config, password: password)
        request.httpBody = data
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        if overwrite {
            // Conflict resolution — overwrite unconditionally; no precondition header.
        } else if let etag = ifMatch {
            // Subsequent upload: only succeed if remote still matches our last-seen version.
            request.setValue(etag, forHTTPHeaderField: "If-Match")
        } else {
            // First upload for a new remote file: only succeed if the file does NOT
            // already exist (prevents silently overwriting a concurrent first upload
            // from another device).
            request.setValue("*", forHTTPHeaderField: "If-None-Match")
        }
        let (_, response) = try await perform(request)
        if response.statusCode == 412 { throw WebDAVError.conflict }
        guard (200...299).contains(response.statusCode) else {
            throw mapStatus(response.statusCode)
        }
        return response.etag
    }

    // MARK: - Internals

    /// Build the full URL for the remote file by splitting `remoteFilename` on "/"
    /// and appending each segment individually so path separators are preserved
    /// (Foundation's `appendingPathComponent` treats its argument as a single
    /// component and percent-encodes embedded "/").
    private func remoteFileURL(config: WebDAVConfig) throws -> URL {
        let segments = config.remoteFilename
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { String($0) }
        guard !segments.isEmpty else { throw WebDAVError.invalidResponse(0) }
        var url = config.serverURL
        for seg in segments {
            url.appendPathComponent(seg, isDirectory: false)
        }
        return url
    }

    /// Issue MKCOL for each parent directory of the remote file (top-down).
    /// 201 Created = created; 405 Method Not Allowed = already exists; anything
    /// else is non-fatal — the subsequent PUT will surface the real error.
    private func ensureParentCollections(for config: WebDAVConfig, password: String) async throws {
        let segments = config.remoteFilename
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { String($0) }
        guard segments.count > 1 else { return }
        var current = config.serverURL
        for seg in segments.dropLast() {
            current.appendPathComponent(seg, isDirectory: true)
            var req = makeRequest(url: current, method: "MKCOL", config: config, password: password)
            req.setValue("application/xml", forHTTPHeaderField: "Content-Type")
            do {
                let (_, resp) = try await perform(req)
                _ = resp
            } catch {
                // MKCOL is best-effort; PUT will authoritatively report failures.
            }
        }
    }

    private func makeRequest(url: URL, method: String, config: WebDAVConfig, password: String) -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("KeePassApp/1.0", forHTTPHeaderField: "User-Agent")
        if let auth = basicAuth(username: config.username, password: password) {
            req.setValue("Basic \(auth)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func basicAuth(username: String, password: String) -> String? {
        let raw = "\(username):\(password)"
        guard let data = raw.data(using: .utf8) else { return nil }
        return data.base64EncodedString()
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: URLResponse
        let method = request.httpMethod ?? "GET"
        print("[WebDAV] → \(method) \(request.url?.absoluteString ?? "?")")
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            let err = error as NSError
            print("[WebDAV] ✗ \(method) \(request.url?.absoluteString ?? "?") error=\(err)")
            if err.domain == NSURLErrorDomain && err.code == NSURLErrorCancelled {
                throw WebDAVError.cancelled
            }
            throw WebDAVError.network(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw WebDAVError.invalidResponse(0)
        }
        print("[WebDAV] ← \(method) \(request.url?.absoluteString ?? "?") status=\(http.statusCode) bytes=\(data.count)")
        if http.statusCode == 401 { throw WebDAVError.unauthorized }
        return (data, http)
    }

    private func mapStatus(_ code: Int) -> WebDAVError {
        switch code {
        case 401, 403: return .unauthorized
        case 404: return .notFound
        case 412: return .conflict
        default: return .invalidResponse(code)
        }
    }

    private func resolvedURL(href: String, base: URL) -> URL? {
        if let u = URL(string: href), u.scheme != nil { return u }
        return URL(string: href, relativeTo: base)?.absoluteURL
    }
}

// MARK: - PROPFIND XML Parser

nonisolated final class WebDAVPropfindParser: NSObject, XMLParserDelegate {
    static let propfindBody = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:propfind xmlns:D="DAV:">
          <D:prop>
            <D:displayname/>
            <D:getcontentlength/>
            <D:getlastmodified/>
            <D:getetag/>
            <D:resourcetype/>
          </D:prop>
        </D:propfind>
        """

    static func parse(data: Data) -> [WebDAVFileItem] {
        let parser = XMLParser(data: data)
        let delegate = WebDAVPropfindParser()
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    private var items: [WebDAVFileItem] = []
    private var currentItem: ItemBuilder?
    private var currentElement: String = ""
    private var currentChars: String = ""
    private var inProp = false
    private var isCollection = false

    private struct ItemBuilder {
        var href: String = ""
        var displayName: String = ""
        var contentLength: Int64?
        var lastModified: Date?
        var etag: String?
        var isCollection: Bool = false
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String : String] = [:]) {
        let local = localName(elementName)
        currentElement = local
        currentChars = ""
        switch local {
        case "response":
            currentItem = ItemBuilder()
            isCollection = false
        case "prop":
            inProp = true
        case "collection":
            currentItem?.isCollection = true
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentChars += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = localName(elementName)
        let text = currentChars.trimmingCharacters(in: .whitespacesAndNewlines)

        switch local {
        case "href":
            currentItem?.href = text
        case "displayname" where inProp:
            currentItem?.displayName = text
        case "getcontentlength" where inProp:
            currentItem?.contentLength = Int64(text)
        case "getlastmodified" where inProp:
            currentItem?.lastModified = parseDate(text)
        case "getetag" where inProp:
            var etag = text
            if etag.hasPrefix("\"") && etag.hasSuffix("\"") && etag.count >= 2 {
                etag = String(etag.dropFirst().dropLast())
            }
            currentItem?.etag = etag
        case "prop":
            inProp = false
        case "response":
            if var item = currentItem {
                item.isCollection = item.isCollection || isCollection
                // Filter out collection (directory) entries
                if !item.isCollection {
                    items.append(WebDAVFileItem(
                        href: item.href,
                        displayName: item.displayName,
                        contentLength: item.contentLength,
                        lastModified: item.lastModified,
                        etag: item.etag
                    ))
                }
            }
            currentItem = nil
            isCollection = false
        default:
            break
        }
        currentChars = ""
        currentElement = ""
    }

    private func localName(_ qName: String) -> String {
        if let idx = qName.firstIndex(of: ":") {
            return String(qName[qName.index(after: idx)...])
        }
        return qName
    }

    private func parseDate(_ text: String) -> Date? {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(identifier: "GMT")
        // RFC 1123
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        if let d = fmt.date(from: text) { return d }
        // RFC 850 / asctime fallback
        fmt.dateFormat = "EEEE, dd-MMM-yy HH:mm:ss 'GMT'"
        if let d = fmt.date(from: text) { return d }
        fmt.dateFormat = "EEE MMM d HH:mm:ss yyyy"
        return fmt.date(from: text)
    }
}

// MARK: - HTTPURLResponse helpers

nonisolated extension HTTPURLResponse {
    var etag: String? {
        guard var e = value(forHTTPHeaderField: "ETag") else { return nil }
        if e.hasPrefix("\"") && e.hasSuffix("\"") && e.count >= 2 {
            e = String(e.dropFirst().dropLast())
        }
        return e
    }

    var lastModified: Date? {
        guard let text = value(forHTTPHeaderField: "Last-Modified") else { return nil }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = TimeZone(identifier: "GMT")
        fmt.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return fmt.date(from: text)
    }
}
