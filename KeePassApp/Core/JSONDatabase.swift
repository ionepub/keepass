import Foundation
import SwiftUI
import UniformTypeIdentifiers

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

struct JSONDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let data: Data

    init(_ data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

extension JSONDatabase: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    init(configuration: ReadConfiguration) throws {
        let data = configuration.file.regularFileContents ?? Data()
        self = try JSONDecoder().decode(JSONDatabase.self, from: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .prettyPrinted
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(self)
        return FileWrapper(regularFileWithContents: data)
    }
}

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
