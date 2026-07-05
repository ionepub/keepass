import SwiftUI

struct SidebarView: View {
    @EnvironmentObject var appState: AppState
    @Binding var selection: SidebarSelection?
    let focusSearch: () -> Void

    var body: some View {
        List(selection: $selection) {
            Section {
                NavigationLink(value: SidebarSelection.totp) {
                    Label("动态密码", systemImage: "key.viewfinder")
                }

                NavigationLink(value: SidebarSelection.all) {
                    Label("全部账号", systemImage: "list.bullet")
                }

                NavigationLink(value: SidebarSelection.favorites) {
                    Label("我的收藏", systemImage: "heart")
                }
            }

            Section("标签") {
                ForEach(appState.allTags, id: \.self) { tag in
                    NavigationLink(value: SidebarSelection.tag(tag)) {
                        Label(tag, systemImage: "tag.fill")
                    }
                }
            }

            Section {
                NavigationLink(value: SidebarSelection.settings) {
                    Label("设置", systemImage: "gearshape")
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("账号本子")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: { appState.showingAddEntry = true }) {
                    Image(systemName: "plus")
                }
                .disabled(appState.isLocked)
            }
            ToolbarItem(placement: .primaryAction) {
                Button(action: focusSearch) {
                    Image(systemName: "magnifyingglass")
                }
                .disabled(appState.isLocked)
            }
        }
    }
}

#Preview {
    @Previewable @StateObject var appState = AppState()
    return SidebarView(selection: .constant(.all), focusSearch: {})
        .environmentObject(appState)
}
