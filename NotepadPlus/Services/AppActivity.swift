import Combine
import Foundation
import UIKit

/// Whether NotepadPlus is the frontmost app and whether the Mac is in Low
/// Power Mode. Decorative animation and idle polling key off this so a
/// background window costs (almost) nothing.
@MainActor
final class AppActivity: ObservableObject {
    static let shared = AppActivity()

    @Published private(set) var isActive: Bool
    @Published private(set) var isLowPowerMode: Bool

    /// Titlebar signatures and other purely decorative motion.
    var allowsAmbientAnimation: Bool { isActive && !isLowPowerMode }

    private var observers: [NSObjectProtocol] = []

    private init() {
        isActive = Self.appKitIsActive() ?? (UIApplication.shared.applicationState == .active)
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        let center = NotificationCenter.default
        // Mac Catalyst does not send UIKit's resign-active when another app
        // comes to the front; AppKit's own notifications do arrive.
        let updates: [(Notification.Name, @MainActor (AppActivity) -> Void)] = [
            (Notification.Name("NSApplicationDidBecomeActiveNotification"), { $0.setActive(true) }),
            (Notification.Name("NSApplicationDidResignActiveNotification"), { $0.setActive(false) }),
            (Notification.Name("NSApplicationDidHideNotification"), { $0.setActive(false) }),
            (UIApplication.didBecomeActiveNotification, { $0.setActive(true) }),
            (UIApplication.willResignActiveNotification, { $0.setActive(false) }),
            (UIApplication.didEnterBackgroundNotification, { $0.setActive(false) }),
            (Notification.Name.NSProcessInfoPowerStateDidChange, { activity in
                let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                if activity.isLowPowerMode != lowPower { activity.isLowPowerMode = lowPower }
            })
        ]
        observers = updates.map { name, update in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    update(self)
                }
            }
        }
    }

    private func setActive(_ active: Bool) {
        if isActive != active { isActive = active }
    }

    /// `NSApp.isActive`. On Mac Catalyst UIKit reports `.active` for a window
    /// that is merely visible behind another app.
    private static func appKitIsActive() -> Bool? {
        let sharedSelector = NSSelectorFromString("sharedApplication")
        guard let appClass = NSClassFromString("NSApplication") as? NSObject.Type,
              appClass.responds(to: sharedSelector),
              let app = appClass.perform(sharedSelector)?.takeUnretainedValue() as? NSObject
        else { return nil }
        return app.value(forKey: "active") as? Bool
    }
}

/// A `Timer` that only runs while the app is frontmost. Activation fires the
/// handler once immediately so nothing that changed in the background is
/// missed, then resumes the regular interval.
@MainActor
final class ForegroundTimer {
    private let interval: TimeInterval
    private let handler: () -> Void
    private var timer: Timer?
    private var wasSuspended = false
    private var activitySubscription: AnyCancellable?

    init(interval: TimeInterval, handler: @escaping () -> Void) {
        self.interval = interval
        self.handler = handler
        activitySubscription = AppActivity.shared.$isActive
            .removeDuplicates()
            .sink { [weak self] active in
                guard let self else { return }
                if active {
                    if self.wasSuspended { self.handler() }
                    self.wasSuspended = false
                    self.schedule()
                } else {
                    self.wasSuspended = true
                    self.timer?.invalidate()
                    self.timer = nil
                }
            }
    }

    func invalidate() {
        activitySubscription = nil
        timer?.invalidate()
        timer = nil
    }

    deinit {
        timer?.invalidate()
    }

    private func schedule() {
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.handler() }
        }
        // Lets macOS coalesce this wakeup with others instead of waking the
        // CPU on its own.
        timer.tolerance = interval * 0.25
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}
