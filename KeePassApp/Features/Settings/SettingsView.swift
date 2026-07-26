import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var autoLockService: AutoLockService
    @AppStorage("autoLockTimeout") private var autoLockTimeout = 1 {
        didSet {
            autoLockService.autoLockTimeout = TimeInterval(autoLockTimeout * 60)
        }
    }
    @State private var showingExport = false
    @State private var showingImport = false
    @State private var showingExportWarning = false
    @State private var exportDocument: CSVDocument?

    var body: some View {
        List {
            Section("云同步") {
                NavigationLink {
                    WebDAVSettingsView()
                } label: {
                    Label("WebDAV 同步", systemImage: "arrow.triangle.2.circlepath")
                }
            }

            Section("数据管理") {
                Button(action: { showingExportWarning = true }) {
                    Label("导出为 CSV", systemImage: "arrow.up.doc")
                }
                .disabled(appState.database == nil)

                Button(action: { showingImport = true }) {
                    Label("导入 CSV", systemImage: "arrow.down.doc")
                }
            }

            Section("安全") {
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
                NavigationLink {
                    FAQView()
                } label: {
                    Label("使用帮助", systemImage: "questionmark.circle")
                }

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
        .alert("⚠️ 明文导出警告", isPresented: $showingExportWarning) {
            Button("取消", role: .cancel) { }
            Button("继续导出", role: .destructive) {
                if let db = appState.database {
                    exportDocument = CSVDocument(database: db)
                    showingExport = true
                }
            }
        } message: {
            Text("CSV 文件包含所有账号的明文密码，请妥善保管。建议使用后立即删除，并避免通过不安全的方式传输。")
        }
        .fileExporter(
            isPresented: $showingExport,
            document: exportDocument,
            contentType: .commaSeparatedText,
            defaultFilename: "passwords.csv"
        ) { result in
            exportDocument = nil
            switch result {
            case .success:
                appState.showToast("导出成功", kind: .success)
            case .failure(let error):
                print("[Settings] Export failed: \(error)")
                appState.showToast("导出失败: \(error.localizedDescription)", kind: .error)
            }
        }
        .fileImporter(
            isPresented: $showingImport,
            allowedContentTypes: [.commaSeparatedText, .data]
        ) { result in
            if case .success(let url) = result {
                let started = url.startAccessingSecurityScopedResource()
                defer { if started { url.stopAccessingSecurityScopedResource() } }
                do {
                    let data = try Data(contentsOf: url)
                    // 尝试 UTF-8 编码
                    let string: String
                    if let utf8Str = String(data: data, encoding: .utf8) {
                        string = utf8Str
                    } else {
                        // 尝试 GBK 编码 (kCFStringEncodingGB_18030_2000 = 158)
                        let cfEncoding = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
                        let encoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding)
                        guard let gbkStr = String(data: data, encoding: .init(rawValue: encoding)) else {
                            throw NSError(domain: "CSVImport", code: -1, userInfo: [
                                NSLocalizedDescriptionKey: "文件编码不支持（仅支持 UTF-8 和 GBK）"
                            ])
                        }
                        string = gbkStr
                    }
                    let raw = try CSVTool.parse(csv: string)
                    let entries = CSVTool.convertToEntries(raw: raw)
                    guard !entries.isEmpty else {
                        throw NSError(domain: "CSVImport", code: -2, userInfo: [
                            NSLocalizedDescriptionKey: "CSV 文件中没有有效数据，请检查格式"
                        ])
                    }
                    if let current = appState.database {
                        appState.database = KPXDatabase(
                            entries: current.entries + entries,
                            groups: current.groups,
                            metadata: current.metadata
                        )
                    } else {
                        appState.database = KPXDatabase(
                            entries: entries,
                            groups: [],
                            metadata: KPXMetadata(name: "导入的数据库", description: nil, generator: "KeePassApp", databaseName: nil)
                        )
                    }
                    appState.showToast("已导入 \(entries.count) 条账号", kind: .success)
                } catch {
                    print("[Settings] Import error: \(error)")
                    appState.showToast("导入失败: \(error.localizedDescription)", kind: .error)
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
