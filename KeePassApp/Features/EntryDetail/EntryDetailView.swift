import SwiftUI

struct EntryDetailView: View {
    let entry: KPXEntry
    @Environment(\.dismiss) private var dismiss
    @State private var showingPassword = false
    @State private var copiedField: String?

    var body: some View {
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
                        dismiss()
                    }
                }
                ToolbarItem {
                    Button(action: {}) {
                        Image(systemName: "square.and.pencil")
                    }
                }
                ToolbarItem {
                    Button(action: {}) {
                        Image(systemName: entry.isFavorite ? "heart.fill" : "heart")
                            .foregroundColor(entry.isFavorite ? .yellow : nil)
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

            HStack {
                Group {
                    if isProtected && !isRevealed {
                        Text(String(repeating: "•", count: min(value.count, 12)))
                            .font(.system(.body, design: .monospaced))
                    } else {
                        Text(value)
                            .font(.body)
                    }
                }

                Spacer()

                if isProtected {
                    Button(action: { isRevealed.toggle() }) {
                        Image(systemName: isRevealed ? "eye.slash" : "eye")
                            .foregroundColor(.secondary)
                    }
                }

                Button(action: copyToPasteboard) {
                    Image(systemName: "doc.on.doc")
                        .foregroundColor(.green)
                }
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
    }
}

struct EntryDetailView_Previews: PreviewProvider {
    static var previews: some View {
        EntryDetailView(
            entry: KPXEntry(
                title: "微信 (Demo)",
                username: "WeiXin",
                password: "demo_password_123",
                url: nil,
                notes: "这是一个演示账号",
                tags: ["社交媒体"],
                customFields: [],
                lastModified: Date(),
                isFavorite: true
            )
        )
    }
}
