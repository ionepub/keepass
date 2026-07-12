import Foundation

struct DatabaseReference: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
    let bookmarkData: Data
    var webdav: WebDAVConfig?
    var webdavLastSync: Date?
    var webdavLastETag: String?
    var lastUsedAt: Date
}

enum PendingSaveContext {
    case createNew(database: KPXDatabase, masterPassword: String, encryptedData: Data)
    case webdavDownload(pick: WebDAVPickedDatabase)

    var suggestedFilename: String {
        switch self {
        case .createNew:
            return "mydb.kdbx"
        case .webdavDownload(let pick):
            return pick.suggestedFilename
        }
    }

    var exportData: Data {
        switch self {
        case .createNew(_, _, let data):
            return data
        case .webdavDownload(let pick):
            return pick.fileData
        }
    }
}
