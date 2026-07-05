import SwiftUI
import Combine

class AppState: ObservableObject {
    @Published var database: KPXDatabase?
    @Published var isLocked = true
    @Published var selectedEntry: KPXEntry?
    @Published var showingAddEntry = false
    @Published var showingEditor: KPXEntry? = nil
    @Published var databaseFileURL: URL?
    var masterPassword: String?

    private var cancellables = Set<AnyCancellable>()

    var entries: [KPXEntry] {
        database?.entries ?? []
    }

    var allTags: [String] {
        database?.allTags ?? []
    }

    init() {
        $database
            .debounce(for: .seconds(2), scheduler: DispatchQueue.main)
            .sink { [weak self] db in
                guard let self = self else { return }
                guard !self.isLocked, let db = db, let url = self.databaseFileURL, let password = self.masterPassword else {
                    return
                }
                print("[AppState] Auto-saving database to \(url.path)")
                Task {
                    do {
                        try await KDBXManager.shared.saveDatabase(db, to: url, password: password)
                        print("[AppState] Auto-save succeeded")
                    } catch {
                        print("[AppState] Auto-save failed: \(error)")
                    }
                }
            }
            .store(in: &cancellables)
    }

    func lockDatabase() {
        if let url = databaseFileURL {
            DatabaseBookmark.stopAccessing(url)
        }
        database = nil
        databaseFileURL = nil
        isLocked = true
        selectedEntry = nil
        showingAddEntry = false
        showingEditor = nil
        masterPassword = nil
    }
}
