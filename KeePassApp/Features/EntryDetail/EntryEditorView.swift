import SwiftUI
import UniformTypeIdentifiers

struct EntryEditorView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    enum Mode {
        case add
        case edit(KPXEntry)

        var isAdd: Bool {
            if case .add = self { return true }
            return false
        }
    }

    let mode: Mode

    @State private var title = ""
    @State private var username = ""
    @State private var password = ""
    @State private var url = ""
    @State private var notes = ""
    @State private var selectedTags: Set<String> = []
    @State private var customFields: [KPXCustomField] = []
    @State private var showingTagPicker = false
    @State private var showingPasswordGenerator = false
    @State private var showingPassword = false

    init(mode: Mode) {
        self.mode = mode
        if case .edit(let entry) = mode {
            _title = State(initialValue: entry.title)
            _username = State(initialValue: entry.username)
            _password = State(initialValue: entry.password)
            _url = State(initialValue: entry.url ?? "")
            _notes = State(initialValue: entry.notes ?? "")
            _selectedTags = State(initialValue: Set(entry.tags))
            _customFields = State(initialValue: entry.customFields)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        HStack(alignment: .center, spacing: 12) {
                            Text("标题")
                                .frame(width: 56, alignment: .trailing)
                            TextField("", text: $title)
                                .textFieldStyle(.roundedBorder)
                        }
                        HStack(alignment: .center, spacing: 12) {
                            Text("用户名")
                                .frame(width: 56, alignment: .trailing)
                            TextField("", text: $username)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(alignment: .center, spacing: 12) {
                                Text("密码")
                                    .frame(width: 56, alignment: .trailing)
                                Group {
                                    if showingPassword {
                                        TextField("", text: $password)
                                    } else {
                                        SecureField("", text: $password)
                                    }
                                }
                                .textFieldStyle(.roundedBorder)
                            }
                            HStack(spacing: 12) {
                                Color.clear.frame(width: 56 + 12, height: 1)
                                passwordButtons
                            }
                        }
                        HStack(alignment: .center, spacing: 12) {
                            Text("网址")
                                .frame(width: 56, alignment: .trailing)
                            TextField("", text: $url)
                                .textFieldStyle(.roundedBorder)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section("标签") {
                    NavigationLink {
                        TagPickerView(selectedTags: $selectedTags)
                    } label: {
                        if selectedTags.isEmpty {
                            Text("未选择")
                                .foregroundColor(.secondary)
                        } else {
                            Text(selectedTags.sorted().joined(separator: ", "))
                                .foregroundColor(.primary)
                        }
                    }
                }

                Section("自定义字段") {
                    if customFields.isEmpty {
                        Text("暂无自定义字段")
                            .foregroundColor(.secondary)
                    } else {
                        ForEach($customFields) { $field in
                            HStack(spacing: 8) {
                                TextField("名称", text: $field.key)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(maxWidth: 160)
                                TextField("值", text: $field.value)
                                    .textFieldStyle(.roundedBorder)
                            }
                        }
                        .onDelete { customFields.remove(atOffsets: $0) }
                    }

                    Button(action: addCustomField) {
                        Label("添加字段", systemImage: "plus.circle")
                    }
                }

                Section("备注") {
                    TextEditor(text: $notes)
                        .frame(minHeight: 100)
                        .font(.body)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(mode.isAdd ? "添加账号" : "编辑账号")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("保存", action: save)
                        .disabled(title.isEmpty || username.isEmpty)
                }
            }
            .sheet(isPresented: $showingPasswordGenerator) {
                PasswordGeneratorContent(
                    password: $password,
                    onDone: { showingPasswordGenerator = false }
                )
            }
        }
        #if os(macOS)
        .frame(minWidth: 600, minHeight: 560)
        #endif
    }

    private func addCustomField() {
        customFields.append(KPXCustomField(key: "", value: "", isProtected: false))
    }

    @ViewBuilder
    private var passwordButtons: some View {
        HStack(spacing: 16) {
            Button {
                showingPassword.toggle()
            } label: {
                Label(showingPassword ? "隐藏密码" : "显示密码",
                      systemImage: showingPassword ? "eye.slash" : "eye")
            }
            Button {
                password = PasswordGenerator().generate()
            } label: {
                Label("随机生成", systemImage: "wand.and.stars")
            }
            Button {
                showingPasswordGenerator = true
            } label: {
                Label("生成器", systemImage: "slider.horizontal.3")
            }
            Spacer()
        }
        .buttonStyle(.plain)
        .font(.footnote)
        .foregroundColor(.blue)
    }

    private func save() {
        print("[EntryEditorView] save() called, mode=\(mode.isAdd ? "add" : "edit")")
        guard let db = appState.database else {
            print("[EntryEditorView] save() - no database!")
            return
        }
        print("[EntryEditorView] current entries count: \(db.entries.count)")

        let entry = KPXEntry(
            id: {
                if case .edit(let existing) = mode { return existing.id }
                return UUID()
            }(),
            title: title,
            username: username,
            password: password,
            url: url.isEmpty ? nil : url,
            notes: notes.isEmpty ? nil : notes,
            tags: Array(selectedTags).sorted(),
            customFields: customFields,
            lastModified: Date(),
            isFavorite: {
                if case .edit(let existing) = mode { return existing.isFavorite }
                return false
            }()
        )

        var entries = db.entries
        if case .edit(let existing) = mode {
            entries.removeAll { $0.id == existing.id }
        }
        entries.append(entry)

        print("[EntryEditorView] new entries count: \(entries.count)")

        appState.database = KPXDatabase(
            entries: entries,
            groups: db.groups,
            metadata: db.metadata
        )

        appState.showingAddEntry = false
        appState.showingEditor = nil
        print("[EntryEditorView] entry saved: \(entry.title)")
        dismiss()
    }
}

struct TagPickerView: View {
    @EnvironmentObject var appState: AppState
    @Binding var selectedTags: Set<String>
    @State private var newTagName = ""

    var body: some View {
        List {
            Section("现有标签") {
                ForEach(appState.allTags, id: \.self) { tag in
                    Button {
                        if selectedTags.contains(tag) {
                            selectedTags.remove(tag)
                        } else {
                            selectedTags.insert(tag)
                        }
                    } label: {
                        HStack {
                            Text(tag)
                            Spacer()
                            if selectedTags.contains(tag) {
                                Image(systemName: "checkmark").foregroundColor(.green)
                            }
                        }
                    }
                    .foregroundColor(.primary)
                }
            }

            Section("创建新标签") {
                HStack {
                    TextField("标签名称", text: $newTagName)
                    Button("添加", action: addNewTag)
                        .disabled(newTagName.isEmpty)
                }
            }
        }
        .navigationTitle("选择标签")
    }

    private func addNewTag() {
        guard !newTagName.isEmpty else { return }
        selectedTags.insert(newTagName)
        newTagName = ""
    }
}

struct PasswordGeneratorContent: View {
    @Binding var password: String
    let onDone: () -> Void
    @State private var length = 16
    @State private var includeUppercase = true
    @State private var includeLowercase = true
    @State private var includeNumbers = true
    @State private var includeSymbols = false
    @State private var generated: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("预览") {
                    Text(generated)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)

                    Button("刷新") { refresh() }
                }

                Section("选项") {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("长度")
                            Spacer()
                            Text("\(length)")
                                .font(.system(.body, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        Slider(value: Binding(
                            get: { Double(length) },
                            set: { length = Int($0.rounded()) }
                        ), in: 4...64, step: 1)
                    }
                    .padding(.vertical, 2)
                    Toggle("大写字母 (A-Z)", isOn: $includeUppercase)
                    Toggle("小写字母 (a-z)", isOn: $includeLowercase)
                    Toggle("数字 (0-9)", isOn: $includeNumbers)
                    Toggle("特殊符号 (!@#$%)", isOn: $includeSymbols)
                }
            }
            .navigationTitle("密码生成器")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { onDone() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("使用") {
                        password = generated
                        onDone()
                    }
                    .disabled(generated.isEmpty)
                }
            }
            .onAppear { refresh() }
            .onChange(of: length) { _, _ in refresh() }
            .onChange(of: includeUppercase) { _, _ in refresh() }
            .onChange(of: includeLowercase) { _, _ in refresh() }
            .onChange(of: includeNumbers) { _, _ in refresh() }
            .onChange(of: includeSymbols) { _, _ in refresh() }
        }
        #if os(macOS)
        .frame(width: 400, height: 400)
        #endif
    }

    private func refresh() {
        generated = PasswordGenerator(
            length: length,
            includeUppercase: includeUppercase,
            includeLowercase: includeLowercase,
            includeNumbers: includeNumbers,
            includeSymbols: includeSymbols
        ).generate()
    }
}

