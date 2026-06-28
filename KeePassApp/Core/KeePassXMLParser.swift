import Foundation

class KeePassXMLParser: NSObject, XMLParserDelegate {
    private let parser: XMLParser
    private var entries: [KPXEntry] = []
    private var groups: [KPXGroup] = []
    private var currentElement = ""
    private var currentString = ""

    private var entryBuilder = EntryBuilder()
    private var groupBuilder = GroupBuilder()
    private var inEntry = false
    private var inGroup = false

    private var stack: [String] = []

    struct EntryBuilder {
        var uuid = ""
        var title = ""
        var username = ""
        var password = ""
        var url = ""
        var notes = ""
        var tags: [String] = []
        var lastModificationTime = Date()
        var customFields: [KPXCustomField] = []
        var isFavorite = false
        var currentStringKey = ""
        var currentStringValue = ""
        var inString = false
    }

    struct GroupBuilder {
        var name = ""
        var entries: [KPXEntry] = []
    }

    init(data: Data) {
        self.parser = XMLParser(data: data)
        super.init()
        parser.delegate = self
    }

    func parse() throws -> KPXDatabase {
        parser.parse()

        if let error = parser.parserError {
            throw error
        }

        let metadata = KPXMetadata(
            name: "KeePass Database",
            description: nil,
            generator: "KeePass",
            databaseName: nil
        )

        return KPXDatabase(
            entries: entries,
            groups: groups,
            metadata: metadata
        )
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?,
                attributes attributeDict: [String: String]) {
        currentElement = elementName
        currentString = ""
        stack.append(elementName)

        if elementName == "Entry" {
            inEntry = true
            entryBuilder = EntryBuilder()
        } else if elementName == "Group" {
            inGroup = true
            groupBuilder = GroupBuilder()
        } else if elementName == "String" && inEntry {
            entryBuilder.inString = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentString += string
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String,
                namespaceURI: String?, qualifiedName qName: String?) {
        stack.removeLast()

        if elementName == "Entry" {
            inEntry = false
            let entry = KPXEntry(
                title: entryBuilder.title.isEmpty ? "未命名" : entryBuilder.title,
                username: entryBuilder.username,
                password: entryBuilder.password,
                url: entryBuilder.url.isEmpty ? nil : entryBuilder.url,
                notes: entryBuilder.notes.isEmpty ? nil : entryBuilder.notes,
                tags: entryBuilder.tags.isEmpty ? ["默认"] : entryBuilder.tags,
                customFields: entryBuilder.customFields,
                lastModified: entryBuilder.lastModificationTime,
                isFavorite: entryBuilder.isFavorite
            )
            entries.append(entry)
        } else if elementName == "Group" {
            inGroup = false
            let group = KPXGroup(
                name: groupBuilder.name.isEmpty ? "Root" : groupBuilder.name,
                entries: groupBuilder.entries,
                subgroups: []
            )
            groups.append(group)
        } else if inEntry {
            switch elementName {
            case "Title": entryBuilder.title = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
            case "UserName": entryBuilder.username = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
            case "Password": entryBuilder.password = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
            case "URL": entryBuilder.url = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
            case "Notes": entryBuilder.notes = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
            case "Tags":
                let tagsStr = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
                entryBuilder.tags = tagsStr.components(separatedBy: .init(charactersIn: ",;")).filter { !$0.isEmpty }
            case "LastModificationTime":
                entryBuilder.lastModificationTime = parseDate(currentString)
            case "Key" where entryBuilder.inString:
                entryBuilder.currentStringKey = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
            case "Value" where entryBuilder.inString:
                entryBuilder.currentStringValue = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
            case "String":
                entryBuilder.inString = false
                let key = entryBuilder.currentStringKey
                let value = entryBuilder.currentStringValue
                switch key.lowercased() {
                case "title": entryBuilder.title = value
                case "username": entryBuilder.username = value
                case "password": entryBuilder.password = value
                case "url": entryBuilder.url = value
                case "notes": entryBuilder.notes = value
                default:
                    if !key.isEmpty {
                        entryBuilder.customFields.append(KPXCustomField(
                            key: key,
                            value: value,
                            isProtected: false
                        ))
                    }
                }
            default: break
            }
        } else if inGroup && elementName == "Name" {
            groupBuilder.name = currentString.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func parseDate(_ string: String) -> Date {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) {
            return date
        }

        if let data = Data(base64Encoded: string), data.count == 8 {
            let seconds = data.withUnsafeBytes { $0.load(as: UInt64.self) }
            return Date(timeIntervalSince1970: TimeInterval(seconds))
        }

        return Date()
    }
}
