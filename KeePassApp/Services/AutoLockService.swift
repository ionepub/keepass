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
    private var resignDate: Date?
    private var timer: Timer?
    #if os(macOS)
    private var eventMonitor: Any?
    private var lastActivityDate = Date()
    #endif

    private init() {
        #if os(macOS)
        startMonitoring()
        startLocalEventMonitor()
        #else
        startLifecycleMonitoring()
        #endif
    }

    #if !os(macOS)
    private var lifecycleCancellables = Set<AnyCancellable>()

    private func startLifecycleMonitoring() {
        let nc = NotificationCenter.default
        // On iOS we only measure inactivity time when app is backgrounded/resigned-active.
        // This avoids needing to intercept every touch and is how most password managers
        // behave: lock after N seconds in background.
        nc.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in self?.appWillResignActive() }
            .store(in: &lifecycleCancellables)
        nc.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.appDidBecomeActive() }
            .store(in: &lifecycleCancellables)
        nc.publisher(for: UIApplication.didEnterBackgroundNotification)
            .sink { [weak self] _ in self?.appWillResignActive() }
            .store(in: &lifecycleCancellables)
    }

    private func appWillResignActive() {
        resignDate = Date()
        startTimer()
    }

    private func appDidBecomeActive() {
        stopTimer()
        resignDate = nil
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkAutoLock()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func checkAutoLock() {
        guard let resignDate = resignDate, autoLockTimeout > 0 else { return }
        if Date().timeIntervalSince(resignDate) >= autoLockTimeout {
            NotificationCenter.default.post(name: .shouldAutoLock, object: nil)
            stopTimer()
        }
    }
    #endif

    #if os(macOS)
    func startMonitoring() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.checkAutoLockMac()
        }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func updateActivity() {
        lastActivityDate = Date()
    }

    private func checkAutoLockMac() {
        let timeElapsed = Date().timeIntervalSince(lastActivityDate)
        if timeElapsed >= autoLockTimeout && autoLockTimeout > 0 {
            NotificationCenter.default.post(name: .shouldAutoLock, object: nil)
        }
    }
    #else
    func updateActivity() {
        // iOS tracks via app lifecycle instead of per-touch activity.
        // Provided for cross-platform call sites.
    }
    #endif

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
