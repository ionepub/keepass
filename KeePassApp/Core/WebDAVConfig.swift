import Foundation

struct WebDAVConfig: Codable, Equatable {
    let serverURL: URL
    let username: String
    let remoteFilename: String
}
