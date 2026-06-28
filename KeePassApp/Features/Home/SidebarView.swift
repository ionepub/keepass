import SwiftUI

struct SidebarView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        List {
            Section {
                NavigationLink {
                    TOTPView()
                } label: {
                    Label("动态密码", systemImage: "key.viewfinder")
                }

                NavigationLink {
                    EntryListView(filter: .all)
                } label: {
                    Label("全部账号", systemImage: "list.bullet")
                }

                NavigationLink {
                    EntryListView(filter: .favorite)
                } label: {
                    Label("我的收藏", systemImage: "heart")
                }
            }

            Section("标签") {
                ForEach(appState.allTags, id: \.self) { tag in
                    NavigationLink {
                        EntryListView(filter: .tag(tag))
                    } label: {
                        Label(tag, systemImage: tagIcon(for: tag))
                    }
                }
            }

            Section {
                NavigationLink {
                    SettingsView()
                } label: {
                    Label("设置", systemImage: "gearshape")
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("账号本子")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Button(action: {}) {
                    Image(systemName: "plus")
                }
            }
            ToolbarItem(placement: .automatic) {
                Button(action: {}) {
                    Image(systemName: "magnifyingglass")
                }
            }
        }
    }

    private func tagIcon(for tag: String) -> String {
        switch tag {
        case "社交媒体": return "message"
        case "游戏娱乐": return "gamecontroller"
        case "银行卡": return "creditcard"
        default: return "tag"
        }
    }
}

struct SidebarView_Previews: PreviewProvider {
    static var previews: some View {
        let appState = AppState()
        appState.database = KDBXManager.shared.createDemoDatabase()

        return SidebarView()
            .environmentObject(appState)
    }
}
