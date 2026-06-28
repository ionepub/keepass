import Foundation

struct KPXDatabase {
    let entries: [KPXEntry]
    let groups: [KPXGroup]
    let metadata: KPXMetadata

    var allTags: [String] {
        let tags = Set(entries.flatMap { $0.tags })
        return Array(tags).sorted()
    }
}

struct KPXEntry: Identifiable {
    let id = UUID()
    var title: String
    var username: String
    var password: String
    var url: String?
    var notes: String?
    var tags: [String]
    var customFields: [KPXCustomField]
    var lastModified: Date
    var isFavorite: Bool
}

struct KPXCustomField: Identifiable {
    let id = UUID()
    var key: String
    var value: String
    var isProtected: Bool
}

struct KPXGroup: Identifiable {
    let id = UUID()
    var name: String
    var entries: [KPXEntry]
    var subgroups: [KPXGroup]
}

struct KPXMetadata {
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
