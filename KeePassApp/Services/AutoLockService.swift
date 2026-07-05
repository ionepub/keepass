import Foundation
import Combine

#if os(macOS)
import AppKit
#else
import UIKit
#endif

class AutoLockService: ObservableObject {
    static let shared = AutoLockService()

    @Published var autoLockTimeout: TimeInterval = 60
    private var lastActivityDate = Date()
    private var timer: Timer?
    #if os(macOS)
    private var eventMonitor: Any?
    #endif

    private init() {
        startMonitoring()
        #if os(macOS)
        startLocalEventMonitor()
        #else
        startLifecycleMonitoring()
        #endif
    }

    #if !os(macOS)
    private var lifecycleCancellables = Set<AnyCancellable>()

    private func startLifecycleMonitoring() {
        let nc = NotificationCenter.default
        nc.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.updateActivity() }
            .store(in: &lifecycleCancellables)
        nc.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in self?.updateActivity() }
            .store(in: &lifecycleCancellables)
        nc.publisher(for: UIApplication.userDidTakeScreenshotNotification)
            .sink { [weak self] _ in self?.updateActivity() }
            .store(in: &lifecycleCancellables)
    }
    #endif

    func startMonitoring() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkAutoLock()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func updateActivity() {
        lastActivityDate = Date()
    }

    private func checkAutoLock() {
        let timeElapsed = Date().timeIntervalSince(lastActivityDate)
        if timeElapsed >= autoLockTimeout && autoLockTimeout > 0 {
            NotificationCenter.default.post(name: .shouldAutoLock, object: nil)
        }
    }

    #if os(macOS)
    private func startLocalEventMonitor() {
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]) { [weak self] event in
            self?.updateActivity()
            return event
        }
    }
    #endif

    deinit {
        timer?.invalidate()
        #if os(macOS)
        if let monitor = eventMonitor {
            NSEvent.removeMonitor(monitor)
        }
        #endif
    }
}

extension Notification.Name {
    static let shouldAutoLock = Notification.Name("ShouldAutoLock")
}
