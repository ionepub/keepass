import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @AppStorage("requireAuthOnLaunch") private var requireAuthOnLaunch = true
    @AppStorage("autoLockTimeout") private var autoLockTimeout = 1

    var body: some View {
        List {
            Section("云同步") {
                NavigationLink {
                    Text("iCloud 同步设置")
                } label: {
                    Label("iCloud 云同步", systemImage: "cloud")
                }

                NavigationLink {
                    Text("WebDAV 同步设置")
                } label: {
                    Label("WebDAV 云同步", systemImage: "cloud")
                }
            }

            Section("数据管理") {
                Button(action: {}) {
                    Label("导出数据", systemImage: "arrow.up.doc")
                }

                Button(action: {}) {
                    Label("导入数据", systemImage: "arrow.down.doc")
                }
            }

            Section("安全") {
                Toggle(isOn: $requireAuthOnLaunch) {
                    Text("启动时需要验证密码")
                }

                NavigationLink {
                    AutoLockSettingsView(timeout: $autoLockTimeout)
                } label: {
                    HStack {
                        Text("后台自动锁定")
                        Spacer()
                        Text("\(autoLockTimeout) 分钟")
                            .foregroundColor(.secondary)
                    }
                }
            }

            Section {
                Button(role: .destructive, action: appState.lockDatabase) {
                    Label("锁定数据库", systemImage: "lock")
                }
            }

            Section("关于") {
                HStack {
                    Text("版本")
                    Spacer()
                    Text("1.0.0")
                        .foregroundColor(.secondary)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
        .navigationTitle("设置")
    }
}

struct AutoLockSettingsView: View {
    @Binding var timeout: Int

    let options = [1, 5, 10, 15, 30, 60]

    var body: some View {
        List {
            ForEach(options, id: \.self) { option in
                Button(action: { timeout = option }) {
                    HStack {
                        Text("\(option) 分钟")
                        Spacer()
                        if timeout == option {
                            Image(systemName: "checkmark")
                                .foregroundColor(.green)
                        }
                    }
                }
                .foregroundColor(.primary)
            }
        }
        .navigationTitle("自动锁定")
        #if os(iOS)
        .listStyle(.insetGrouped)
        #endif
    }
}

struct SettingsView_Previews: PreviewProvider {
    static var previews: some View {
        SettingsView()
            .environmentObject(AppState())
    }
}
