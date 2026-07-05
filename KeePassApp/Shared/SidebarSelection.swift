import Foundation

enum SidebarSelection: Hashable {
    case totp
    case all
    case favorites
    case tag(String)
    case settings
}
