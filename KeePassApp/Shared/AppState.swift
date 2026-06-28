import SwiftUI
import Combine

class AppState: ObservableObject {
    @Published var database: KPXDatabase?
    @Published var isLocked = true
    @Published var selectedEntry: KPXEntry?

    var entries: [KPXEntry] {
        database?.entries ?? []
    }

    var allTags: [String] {
        database?.allTags ?? []
    }

    func lockDatabase() {
        database = nil
        isLocked = true
        selectedEntry = nil
    }
}
