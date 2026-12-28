import AppKit

@MainActor
final class ExtensionTimeWakeup {
    private let now: () -> Date
    private let fire: () -> Void
    private var timer: Timer?
    private var wake: NotificationToken?
    private var clockChange: NotificationToken?
    private var zoneChange: NotificationToken?

    init(now: @escaping () -> Date, fire: @escaping () -> Void) {
        self.now = now
        self.fire = fire
    }

    isolated deinit { stop() }

    func arm(at date: Date?, observesChanges: Bool) {
        timer?.invalidate()
        timer = nil
        guard observesChanges else { return stop() }
        if let date {
            let delay = max(0, date.timeIntervalSince(now()))
            let timer = Timer(timeInterval: delay, repeats: false) { [weak self] fired in
                let identifier = ObjectIdentifier(fired)
                MainActor.assumeIsolated {
                    guard let self, let timer = self.timer, ObjectIdentifier(timer) == identifier else {
                        return
                    }
                    self.fire()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
        guard wake == nil else { return }
        wake = observe(NSWorkspace.didWakeNotification, on: NSWorkspace.shared.notificationCenter)
        clockChange = observe(.NSSystemClockDidChange, on: .default)
        zoneChange = observe(.NSSystemTimeZoneDidChange, on: .default)
    }

    private func observe(_ name: Notification.Name, on center: NotificationCenter) -> NotificationToken {
        let observer = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.fire() }
        }
        return NotificationToken(observer, center: center)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        wake = nil
        clockChange = nil
        zoneChange = nil
    }
}
