import SwiftUI

#if !os(macOS)
import UIKit
#endif

@main
struct KeePassAppApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var autoLockService = AutoLockService.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(autoLockService)
                .onReceive(NotificationCenter.default.publisher(for: .shouldAutoLock)) { _ in
                    if !appState.isLocked {
                        appState.lockDatabase()
                    }
                }
                #if !os(macOS)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
                    // Touching UI updates activity timestamp.
                    autoLockService.updateActivity()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                    autoLockService.updateActivity()
                }
                #endif
        }
        #if os(macOS)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建账号") {
                    appState.showingAddEntry = true
                }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(appState.isLocked)
            }
            CommandGroup(after: .newItem) {
                Button("锁定数据库") {
                    appState.lockDatabase()
                }
                .keyboardShortcut("l", modifiers: .command)
                .disabled(appState.isLocked)
            }
        }
        #endif
    }
}
