import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var autoLockService: AutoLockService
    @State private var selectedSidebarItem: SidebarSelection? = .all
    @State private var searchText = ""
    @State private var navPath = NavigationPath()
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $selectedSidebarItem, focusSearch: focusSearch)
                .navigationSplitViewColumnWidth(min: 200, ideal: 250)
        } detail: {
            NavigationStack(path: $navPath) {
                detailRoot
            }
            .sheet(isPresented: $appState.showingAddEntry) {
                EntryEditorView(mode: .add)
                    .environmentObject(appState)
                    .environmentObject(autoLockService)
            }
            .sheet(item: $appState.showingEditor) { entry in
                EntryEditorView(mode: .edit(entry))
                    .environmentObject(appState)
                    .environmentObject(autoLockService)
            }
            .sheet(item: $appState.selectedEntry) { entry in
                EntryDetailView(entryID: entry.id)
                    .environmentObject(appState)
            }
        }
        .onChange(of: selectedSidebarItem) { _, _ in
            navPath = NavigationPath()
        }
        .onChange(of: appState.isLocked) { _, locked in
            if locked {
                navPath = NavigationPath()
            }
        }
    }

    @ViewBuilder
    private var detailRoot: some View {
        if appState.isLocked {
            LockView()
        } else {
            switch selectedSidebarItem {
            case .totp:
                TOTPView()
            case .all:
                EntryListView(filter: .all, searchText: $searchText, focusSearch: $isSearchFocused)
            case .favorites:
                EntryListView(filter: .favorite, searchText: $searchText, focusSearch: $isSearchFocused)
            case .tag(let tag):
                EntryListView(filter: .tag(tag), searchText: $searchText, focusSearch: $isSearchFocused)
            case .settings:
                SettingsView()
            case nil:
                EntryListView(filter: .all, searchText: $searchText, focusSearch: $isSearchFocused)
            }
        }
    }

    private func focusSearch() {
        if case .all? = selectedSidebarItem {
            isSearchFocused = true
        } else {
            selectedSidebarItem = .all
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                isSearchFocused = true
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppState())
        .environmentObject(AutoLockService.shared)
}
