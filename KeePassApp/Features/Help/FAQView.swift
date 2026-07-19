import SwiftUI

struct FAQView: View {
    @State private var markdown: String
    @State private var lastUpdated: Date?
    @State private var isCheckingForUpdate = false

    init() {
        _markdown = State(initialValue: HelpService.shared.bundledMarkdown())
    }

    var body: some View {
        MarkdownWebView(markdown: markdown, lastUpdated: lastUpdated)
            .navigationTitle("使用帮助")
            #if os(iOS) || os(visionOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    if isCheckingForUpdate {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button(action: refreshFromRemote) {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .task {
                await loadContent()
            }
    }

    private func loadContent() async {
        let content = await HelpService.shared.loadContent()
        await MainActor.run {
            self.markdown = content.markdown
            self.lastUpdated = content.lastUpdated
        }

        if content.source != .remote {
            if let updated = await HelpService.shared.fetchRemoteIfNeeded(force: false) {
                await MainActor.run {
                    self.markdown = updated.markdown
                    self.lastUpdated = updated.lastUpdated
                }
            }
        }
    }

    private func refreshFromRemote() {
        Task {
            isCheckingForUpdate = true
            if let updated = await HelpService.shared.fetchRemoteIfNeeded(force: true) {
                await MainActor.run {
                    self.markdown = updated.markdown
                    self.lastUpdated = updated.lastUpdated
                }
            }
            await MainActor.run {
                isCheckingForUpdate = false
            }
        }
    }
}

#Preview {
    NavigationStack {
        FAQView()
    }
}
