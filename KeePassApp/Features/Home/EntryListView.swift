import SwiftUI

enum EntryFilter: Equatable {
    case all
    case favorite
    case tag(String)
}

struct EntryListView: View {
    @EnvironmentObject var appState: AppState
    @State private var searchText = ""
    let filter: EntryFilter

    private let collation = LocalizedIndexedCollation.current

    var filteredEntries: [KPXEntry] {
        guard let db = appState.database else { return [] }
        var entries: [KPXEntry]

        switch filter {
        case .all:
            entries = db.entries
        case .favorite:
            entries = db.entries.filter { $0.isFavorite }
        case .tag(let tag):
            entries = db.entries.filter { $0.tags.contains(tag) }
        }

        if !searchText.isEmpty {
            entries = entries.filter {
                $0.title.localizedCaseInsensitiveContains(searchText) ||
                $0.username.localizedCaseInsensitiveContains(searchText)
            }
        }

        return entries
    }

    var groupedEntries: [String: [KPXEntry]] {
        Dictionary(grouping: filteredEntries) { entry in
            let first = String(entry.title.prefix(1)).uppercased()
            return first.isLetter ? first : "#"
        }
    }

    var sortedKeys: [String] {
        groupedEntries.keys.sorted { a, b in
            if a == "#" { return false }
            if b == "#" { return true }
            return a < b
        }
    }

    var navigationTitle: String {
        switch filter {
        case .all: return "全部账号"
        case .favorite: return "我的收藏"
        case .tag(let tag): return tag
        }
    }

    var body: some View {
        List {
            ForEach(sortedKeys, id: \.self) { key in
                Section(header: Text(key)) {
                    ForEach(groupedEntries[key] ?? []) { entry in
                        EntryRowView(entry: entry)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                appState.selectedEntry = entry
                            }
                    }
                }
            }
        }
        .listStyle(.inset)
        .navigationTitle(navigationTitle)
        .searchable(text: $searchText, placement: .toolbar)
        .sheet(item: $appState.selectedEntry) { entry in
            EntryDetailView(entry: entry)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: {}) {
                    Image(systemName: "plus")
                }
            }
        }
    }
}

struct EntryRowView: View {
    let entry: KPXEntry

    var body: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color.green.opacity(0.2))
                .frame(width: 40, height: 40)
                .overlay(
                    Text(String(entry.title.prefix(1)))
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.green)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title)
                    .font(.system(size: 16, weight: .medium))

                Text(entry.username)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
            }

            Spacer()

            if entry.isFavorite {
                Image(systemName: "heart.fill")
                    .foregroundColor(.yellow)
                    .font(.system(size: 14))
            }
        }
        .padding(.vertical, 8)
    }
}

struct EntryListView_Previews: PreviewProvider {
    static var previews: some View {
        let appState = AppState()
        appState.database = KDBXManager.shared.createDemoDatabase()
        appState.isLocked = false

        return EntryListView(filter: .all)
            .environmentObject(appState)
    }
}
