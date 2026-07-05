import Foundation

struct KPXDatabase: Codable {
    let entries: [KPXEntry]
    let groups: [KPXGroup]
    let metadata: KPXMetadata

    var allTags: [String] {
        let tags = Set(entries.flatMap { $0.tags })
        return Array(tags).sorted()
    }
}

struct KPXEntry: Identifiable, Codable {
    let id: UUID
    var title: String
    var username: String
    var password: String
    var url: String?
    var notes: String?
    var tags: [String]
    var customFields: [KPXCustomField]
    var lastModified: Date
    var isFavorite: Bool

    init(
        id: UUID = UUID(),
        title: String,
        username: String,
        password: String,
        url: String? = nil,
        notes: String? = nil,
        tags: [String],
        customFields: [KPXCustomField] = [],
        lastModified: Date = Date(),
        isFavorite: Bool = false
    ) {
        self.id = id
        self.title = title
        self.username = username
        self.password = password
        self.url = url
        self.notes = notes
        self.tags = tags
        self.customFields = customFields
        self.lastModified = lastModified
        self.isFavorite = isFavorite
    }
}

struct KPXCustomField: Identifiable, Codable {
    let id: UUID
    var key: String
    var value: String
    var isProtected: Bool

    init(id: UUID = UUID(), key: String, value: String, isProtected: Bool = false) {
        self.id = id
        self.key = key
        self.value = value
        self.isProtected = isProtected
    }
}

struct KPXGroup: Identifiable, Codable {
    let id: UUID
    var name: String
    var entries: [KPXEntry]
    var subgroups: [KPXGroup]

    init(id: UUID = UUID(), name: String, entries: [KPXEntry] = [], subgroups: [KPXGroup] = []) {
        self.id = id
        self.name = name
        self.entries = entries
        self.subgroups = subgroups
    }
}

struct KPXMetadata: Codable {
    var name: String
    var description: String?
    var generator: String?
    var databaseName: String?
}

enum KPXCipher {
    case aes256
    case chacha20
}

enum KDFType {
    case argon2d
    case argon2id
    case aesKdf
}
