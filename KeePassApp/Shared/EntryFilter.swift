import Foundation

enum EntryFilter: Hashable {
    case all
    case favorite
    case tag(String)
}
