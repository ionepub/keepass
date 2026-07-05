import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var autoLockService: AutoLockService
    @AppStorage("requireAuthOnLaunch") private var requireAuthOnLaunch = true
    @AppStorage("autoLockTimeout") private var autoLockTimeout = 1 {
        didSet {
            autoLockService.autoLockTimeout = TimeInterval(autoLockTimeout * 60)
        }
    }
    @State private var showingExport = false
    @State private var showingImport = false
    @State private var exportDocument: JSONDatabase?

    var body: some View {
        List {
            Section("云同步") {
                NavigationLink {
                    Text("iCloud 同步设置（即将推出）")
                        .foregroundColor(.secondary)
                } label: {
                    Label("iCloud 云同步", systemImage: "cloud")
                }

                NavigationLink {
                    Text("WebDAV 同步设置（即将推出）")
                        .foregroundColor(.secondary)
                } label: {
                    Label("WebDAV 云同步", systemImage: "cloud")
                }
            }

            Section("数据管理") {
                Button(action: {
                    if let db = appState.database {
                        exportDocument = JSONDatabase(db)
                        showingExport = true
                    }
                }) {
                    Label("导出为 JSON", systemImage: "arrow.up.doc")
                }
                .disabled(appState.database == nil)

                Button(action: { showingImport = true }) {
                    Label("导入 JSON", systemImage: "arrow.down.doc")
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
        .fileExporter(
            isPresented: $showingExport,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "passwords.json"
        ) { result in
            exportDocument = nil
            if case .failure(let error) = result {
                print("[Settings] Export failed: \(error)")
            }
        }
        .fileImporter(
            isPresented: $showingImport,
            allowedContentTypes: [.json]
        ) { result in
            if case .success(let url) = result {
                do {
                    let data = try Data(contentsOf: url)
                    let jsonDB = try JSONDecoder().decode(JSONDatabase.self, from: data)
                    if let current = appState.database {
                        appState.database = KPXDatabase(
                            entries: current.entries + jsonDB.entries,
                            groups: current.groups + jsonDB.groups,
                            metadata: current.metadata
                        )
                    } else {
                        appState.database = jsonDB.toKPXDatabase()
                    }
                } catch {
                    print("[Settings] Import error: \(error)")
                }
            }
        }
        .onAppear {
            autoLockService.autoLockTimeout = TimeInterval(autoLockTimeout * 60)
        }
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

#Preview {
    SettingsView()
        .environmentObject(AppState())
        .environmentObject(AutoLockService.shared)
}
