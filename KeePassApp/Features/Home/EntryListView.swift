import SwiftUI

struct EntryListView: View {
    @EnvironmentObject var appState: AppState
    let filter: EntryFilter
    @Binding var searchText: String
    var focusSearch: FocusState<Bool>.Binding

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
            let q = searchText.localizedLowercase
            entries = entries.filter { entry in
                entry.title.localizedCaseInsensitiveContains(q) ||
                entry.username.localizedCaseInsensitiveContains(q) ||
                (entry.url?.localizedCaseInsensitiveContains(q) ?? false) ||
                (entry.notes?.localizedCaseInsensitiveContains(q) ?? false) ||
                entry.tags.contains(where: { $0.localizedCaseInsensitiveContains(q) }) ||
                entry.customFields.contains(where: {
                    $0.key.localizedCaseInsensitiveContains(q) ||
                    $0.value.localizedCaseInsensitiveContains(q)
                })
            }
        }

        return entries.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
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

            if filteredEntries.isEmpty && !searchText.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
        .listStyle(.inset)
        .navigationTitle(navigationTitle)
        .searchable(text: $searchText, placement: .toolbar, prompt: "搜索账号")
        .focused(focusSearch)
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

#Preview {
    @Previewable @StateObject var appState = AppState()
    @Previewable @State var search = ""
    @Previewable @FocusState var focus: Bool
    appState.database = KPXDatabase(
        entries: [
            KPXEntry(title: "示例账号", username: "user", password: "pass", tags: [])
        ],
        groups: [],
        metadata: KPXMetadata(name: "Preview", description: nil, generator: nil, databaseName: nil)
    )
    appState.isLocked = false
    return EntryListView(filter: .all, searchText: $search, focusSearch: $focus)
        .environmentObject(appState)
}
