import SwiftUI

struct EntryDetailView: View {
    let entryID: UUID
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var showingPassword = false
    @State private var copiedField: String?
    @State private var showingDeleteConfirmation = false

    private var entry: KPXEntry? {
        appState.database?.entries.first { $0.id == entryID }
    }

    private var isFavorite: Bool {
        entry?.isFavorite ?? false
    }

    private func toggleFavorite() {
        guard let db = appState.database, let current = entry else { return }
        let updatedEntries = db.entries.map { e in
            var mutable = e
            if e.id == current.id {
                mutable.isFavorite.toggle()
            }
            return mutable
        }
        appState.database = KPXDatabase(
            entries: updatedEntries,
            groups: db.groups,
            metadata: db.metadata
        )
    }

    private func deleteEntry() {
        guard let db = appState.database, let current = entry else { return }
        let updatedEntries = db.entries.filter { $0.id != current.id }
        appState.database = KPXDatabase(
            entries: updatedEntries,
            groups: db.groups,
            metadata: db.metadata
        )
        appState.selectedEntry = nil
        dismiss()
    }

    var body: some View {
        NavigationStack {
            if let entry = entry {
                detailContent(for: entry)
            } else {
                ContentUnavailableView("条目已不存在", systemImage: "trash")
                    .navigationTitle("账号详情")
                    #if os(iOS)
                    .navigationBarTitleDisplayMode(.inline)
                    #endif
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭") {
                                appState.selectedEntry = nil
                                dismiss()
                            }
                        }
                    }
            }
        }
    }

    @ViewBuilder
    private func detailContent(for entry: KPXEntry) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(entry.title)
                        .font(.title2)
                        .fontWeight(.semibold)
                }
            }
            .listRowBackground(Color.clear)

            Section {
                FieldRow(
                    label: "账号",
                    value: entry.username,
                    isProtected: false,
                    isRevealed: .constant(true),
                    copiedField: $copiedField
                )

                FieldRow(
                    label: "密码",
                    value: entry.password,
                    isProtected: true,
                    isRevealed: $showingPassword,
                    copiedField: $copiedField
                )

                if let url = entry.url, !url.isEmpty {
                    FieldRow(
                        label: "网址",
                        value: url,
                        isProtected: false,
                        isRevealed: .constant(true),
                        copiedField: $copiedField
                    )
                }

                if let notes = entry.notes, !notes.isEmpty {
                    FieldRow(
                        label: "备注",
                        value: notes,
                        isProtected: false,
                        isRevealed: .constant(true),
                        copiedField: $copiedField
                    )
                }
            }

            if !entry.tags.isEmpty {
                Section("标签") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(entry.tags, id: \.self) { tag in
                                Text(tag)
                                    .font(.subheadline)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Color.green.opacity(0.1))
                                    .foregroundColor(.green)
                                    .cornerRadius(8)
                            }
                        }
                    }
                }
            }

            if !entry.customFields.isEmpty {
                Section("自定义字段") {
                    ForEach(entry.customFields) { field in
                        FieldRow(
                            label: field.key,
                            value: field.value,
                            isProtected: field.isProtected,
                            isRevealed: .constant(!field.isProtected),
                            copiedField: $copiedField
                        )
                    }
                }
            }

            Section {
                HStack {
                    Text("最后修改日期")
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(entry.lastModified.formatted())
                        .foregroundColor(.secondary)
                }
            }
        }
        #if os(iOS)
        .listStyle(.insetGrouped)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationTitle("账号详情")
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 500)
        #endif
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭") {
                    appState.selectedEntry = nil
                    dismiss()
                }
            }
            ToolbarItem {
                Button(action: { appState.showingEditor = entry }) {
                    Image(systemName: "square.and.pencil")
                }
            }
            ToolbarItem {
                Button(action: toggleFavorite) {
                    Image(systemName: isFavorite ? "heart.fill" : "heart")
                        .foregroundColor(isFavorite ? .yellow : nil)
                }
            }
            ToolbarItem(placement: .destructiveAction) {
                Button(action: { showingDeleteConfirmation = true }) {
                    Image(systemName: "trash")
                        .foregroundColor(.red)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let copied = copiedField {
                Text("\(copied) 已复制")
                    .padding()
                    .background(Color.black.opacity(0.8))
                    .foregroundColor(.white)
                    .cornerRadius(10)
                    .padding(.bottom, 20)
                    .transition(.opacity)
            }
        }
        .confirmationDialog(
            "确认删除",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("删除 '\(entry.title)'", role: .destructive) {
                deleteEntry()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此操作不可撤销")
        }
    }
}

struct FieldRow: View {
    let label: String
    let value: String
    let isProtected: Bool
    @Binding var isRevealed: Bool
    @Binding var copiedField: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.subheadline)
                .foregroundColor(.secondary)

            HStack(spacing: 8) {
                Group {
                    if isProtected && !isRevealed {
                        Text(String(repeating: "•", count: min(value.count, 12)))
                            .font(.system(.body, design: .monospaced))
                    } else {
                        Text(value)
                            .font(.body)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
                .layoutPriority(0)

                Spacer()
                    .layoutPriority(0)

                HStack(spacing: 8) {
                    if isProtected {
                        Button(action: { isRevealed.toggle() }) {
                            Image(systemName: isRevealed ? "eye.slash" : "eye")
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }

                    Button(action: copyToPasteboard) {
                        Image(systemName: "doc.on.doc")
                            .foregroundColor(.green)
                    }
                    .buttonStyle(.plain)
                }
                .layoutPriority(1)
            }
        }
        .padding(.vertical, 4)
    }

    private func copyToPasteboard() {
        Pasteboard.setString(value)

        withAnimation {
            copiedField = label
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            withAnimation {
                copiedField = nil
            }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            Pasteboard.clear()
        }
    }
}

#Preview {
    let entry = KPXEntry(
        title: "示例账号",
        username: "username",
        password: "password",
        url: "https://example.com",
        notes: "备注信息",
        tags: ["常用"],
        customFields: [],
        lastModified: Date(),
        isFavorite: true
    )
    let state = AppState()
    state.database = KPXDatabase(entries: [entry], groups: [], metadata: KPXMetadata(name: "p", description: nil, generator: nil, databaseName: nil))
    state.isLocked = false
    return EntryDetailView(entryID: entry.id)
        .environmentObject(state)
}
