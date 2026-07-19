import SwiftUI

struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var autoLockService: AutoLockService
    @State private var selectedSidebarItem: SidebarSelection? = .all
    @State private var searchText = ""
    @State private var navPath = NavigationPath()
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        ZStack(alignment: .top) {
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
                .sheet(isPresented: $appState.showingHelp) {
                    NavigationStack {
                        FAQView()
                    }
                    #if os(macOS)
                    .frame(minWidth: 560, minHeight: 680)
                    #endif
                }
            }

            if let toast = appState.toast {
                ToastBanner(message: toast)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .padding(.top, 8)
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: appState.toast?.id)
        .onChange(of: selectedSidebarItem) { _, _ in
            navPath = NavigationPath()
        }
        .onChange(of: appState.isLocked) { _, locked in
            if locked {
                navPath = NavigationPath()
                selectedSidebarItem = .all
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

private struct ToastBanner: View {
    let message: ToastMessage

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: iconName)
                .foregroundColor(iconColor)
            Text(message.text)
                .font(.footnote)
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(.ultraThinMaterial)
                .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
        )
        .padding(.horizontal, 16)
    }

    private var iconName: String {
        switch message.kind {
        case .success: return "checkmark.circle.fill"
        case .error: return "exclamationmark.circle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private var iconColor: Color {
        switch message.kind {
        case .success: return .green
        case .error: return .red
        case .info: return .blue
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(AppState())
        .environmentObject(AutoLockService.shared)
}
