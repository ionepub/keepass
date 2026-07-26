import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 内部 JSON 存储格式（用于加密，不暴露给用户）

struct JSONDatabase: Codable {
    let entries: [KPXEntry]
    let groups: [KPXGroup]
    let metadata: KPXMetadata

    init(_ database: KPXDatabase) {
        self.entries = database.entries
        self.groups = database.groups
        self.metadata = database.metadata
    }

    func toKPXDatabase() -> KPXDatabase {
        KPXDatabase(entries: entries, groups: groups, metadata: metadata)
    }
}

// MARK: - CSV 导入导出（通用格式，面向用户）

struct CSVRaw {
    let headers: [String]
    let rows: [[String]]
}

enum CSVParseError: Error {
    case invalidFormat
    case noData
    case noHeaders
}

/// CSV 工具类：处理通用密码管理器格式的导入导出
enum CSVTool {
    // MARK: - 字段映射（支持多种常见密码管理器的字段名）

    private static let titleFields = ["name", "title", "Name", "Title", "登录名称", "项目名称", "标题", "名称"]
    private static let usernameFields = ["username", "Username", "login_username", "用户名", "账号", "user", "User"]
    private static let passwordFields = ["password", "Password", "login_password", "密码", "pass", "Pass"]
    private static let urlFields = ["url", "uri", "URL", "URI", "login_uri", "website", "网址", "链接", "Website"]
    private static let notesFields = ["notes", "Notes", "note", "备注", "注释", "Note"]
    private static let tagsFields = ["tags", "Tags", "标签", "folder", "Folder", "分组"]

    // MARK: - 导出 CSV

    /// 导出数据库为 CSV 字符串（UTF-8，通用格式）
    static func export(database: KPXDatabase) -> String {
        let headers = ["name", "username", "password", "url", "notes", "tags"]

        var lines = [headers.joined(separator: ",")]

        for entry in database.entries {
            let title = escapeCSVField(entry.title)
            let username = escapeCSVField(entry.username)
            let password = escapeCSVField(entry.password)
            let url = escapeCSVField(entry.url ?? "")
            let notes = escapeCSVField(entry.notes ?? "")
            let tags = escapeCSVField(entry.tags.joined(separator: ","))

            lines.append([title, username, password, url, notes, tags].joined(separator: ","))
        }

        return lines.joined(separator: "\r\n")
    }

    /// 按照 RFC 4180 转义 CSV 字段
    private static func escapeCSVField(_ field: String) -> String {
        // 包含逗号、双引号、换行的字段需要用双引号包裹
        let needsQuotes = field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r")

        // 双引号转义为两个双引号
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")

        return needsQuotes ? "\"\(escaped)\"" : escaped
    }

    // MARK: - 导入 CSV

    /// 解析 CSV 字符串为原始行列数据
    static func parse(csv string: String) throws -> CSVRaw {
        var rows: [[String]] = []
        var currentField = ""
        var inQuotes = false
        var currentRow: [String] = []

        var characters = Array(string.unicodeScalars)
        if characters.first == "\u{FEFF}" {
            characters.removeFirst()
        }
        var i = 0

        while i < characters.count {
            let char = characters[i]
            let nextChar = i + 1 < characters.count ? characters[i + 1] : nil

            if inQuotes {
                if char == "\"" && nextChar == "\"" {
                    currentField.unicodeScalars.append("\"")
                    i += 2
                    continue
                } else if char == "\"" {
                    inQuotes = false
                    i += 1
                    continue
                } else {
                    currentField.unicodeScalars.append(char)
                    i += 1
                    continue
                }
            }

            switch char {
            case "\"":
                inQuotes = true
                i += 1
            case ",":
                currentRow.append(currentField)
                currentField = ""
                i += 1
            case "\r":
                currentRow.append(currentField)
                rows.append(currentRow)
                currentRow = []
                currentField = ""
                i += nextChar == "\n" ? 2 : 1
            case "\n":
                currentRow.append(currentField)
                rows.append(currentRow)
                currentRow = []
                currentField = ""
                i += 1
            default:
                currentField.unicodeScalars.append(char)
                i += 1
            }
        }

        guard !inQuotes else {
            throw CSVParseError.invalidFormat
        }

        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            rows.append(currentRow)
        }

        rows = rows.filter { !$0.allSatisfy(\.isEmpty) }

        guard let headers = rows.first, !headers.isEmpty else {
            throw CSVParseError.noHeaders
        }

        return CSVRaw(headers: headers, rows: Array(rows.dropFirst()))
    }

    /// 将原始 CSV 数据转换为 KPXEntry 数组（自动匹配字段）
    static func convertToEntries(raw: CSVRaw) -> [KPXEntry] {
        let headerIndices = mapHeaders(raw.headers)

        return raw.rows.map { row in
            let title = fieldValue(in: row, indices: headerIndices.title, fallback: "未命名")
            let username = fieldValue(in: row, indices: headerIndices.username, fallback: "")
            let password = fieldValue(in: row, indices: headerIndices.password, fallback: "")
            let url = optionalFieldValue(in: row, indices: headerIndices.url)
            let notes = optionalFieldValue(in: row, indices: headerIndices.notes)
            let tags = parseTags(fieldValue(in: row, indices: headerIndices.tags, fallback: ""))

            return KPXEntry(
                title: title.isEmpty ? "未命名" : title,
                username: username,
                password: password,
                url: url,
                notes: notes,
                tags: tags
            )
        }
    }

    /// 映射表头到字段索引
    private static func mapHeaders(_ headers: [String]) -> (
        title: [Int],
        username: [Int],
        password: [Int],
        url: [Int],
        notes: [Int],
        tags: [Int]
    ) {
        var titleIndices: [Int] = []
        var usernameIndices: [Int] = []
        var passwordIndices: [Int] = []
        var urlIndices: [Int] = []
        var notesIndices: [Int] = []
        var tagsIndices: [Int] = []

        for (index, header) in headers.enumerated() {
            let normalized = header.trimmingCharacters(in: .whitespaces)

            if titleFields.contains(normalized) {
                titleIndices.append(index)
            } else if usernameFields.contains(normalized) {
                usernameIndices.append(index)
            } else if passwordFields.contains(normalized) {
                passwordIndices.append(index)
            } else if urlFields.contains(normalized) {
                urlIndices.append(index)
            } else if notesFields.contains(normalized) {
                notesIndices.append(index)
            } else if tagsFields.contains(normalized) {
                tagsIndices.append(index)
            }
        }

        return (titleIndices, usernameIndices, passwordIndices, urlIndices, notesIndices, tagsIndices)
    }

    /// 获取字段值（支持多个候选索引，返回非可选字符串）
    private static func fieldValue(in row: [String], indices: [Int], fallback: String) -> String {
        for index in indices where index < row.count {
            let value = row[index]
            if !value.isEmpty {
                return value
            }
        }
        return fallback
    }

    /// 获取可选字段值（支持多个候选索引，返回可选字符串）
    private static func optionalFieldValue(in row: [String], indices: [Int]) -> String? {
        for index in indices where index < row.count {
            let value = row[index]
            if !value.isEmpty {
                return value
            }
        }
        return nil
    }

    /// 解析标签字段（支持逗号、分号、空格分隔）
    private static func parseTags(_ tagsString: String) -> [String] {
        guard !tagsString.isEmpty else {
            return []
        }

        let separators = CharacterSet(charactersIn: ",;；，")
        return tagsString.components(separatedBy: separators)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}

// MARK: - CSV FileDocument

struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    let data: Data
    let entries: [KPXEntry]

    /// 用于导出：从数据库生成 CSV 数据
    init(database: KPXDatabase) {
        let csvString = CSVTool.export(database: database)
        self.data = csvString.data(using: .utf8) ?? Data()
        self.entries = []
    }

    /// 用于导入：解析 CSV 文件
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CSVParseError.noData
        }

        // 尝试 UTF-8 编码，失败时尝试 GBK/GB18030
        var csvString: String? = String(data: data, encoding: .utf8)

        if csvString == nil {
            // 尝试 GBK/GB18030 编码（CFStringEncoding 158 = kCFStringEncodingGB_18030_2000）
            if let nsString = NSString(data: data, encoding: CFStringConvertEncodingToNSStringEncoding(158)) {
                csvString = nsString as String
            }
        }

        guard let string = csvString else {
            throw CSVParseError.noData
        }

        let raw = try CSVTool.parse(csv: string)
        self.entries = CSVTool.convertToEntries(raw: raw)
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - 通用 DataDocument（用于保存 kdbx 文件）

struct DataDocument: FileDocument {
    static var readableContentTypes: [UTType] {
        [UTType(filenameExtension: "kdbx") ?? .data]
    }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
