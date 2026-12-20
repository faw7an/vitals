import Foundation
import UserNotifications

/// Posts a macOS notification when the Dock tile turns amber or red. Needs the app bundle, so it does
/// nothing when run outside one (for example in tests).
@MainActor
final class HeatNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let defaultsKey = "heatNotifications"

    private var policy = HeatNotificationPolicy()
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleURL.pathExtension == "app" ? UNUserNotificationCenter.current() : nil
    }

    var isEnabled: Bool { UserDefaults.standard.object(forKey: Self.defaultsKey) as? Bool ?? true }

    func activate() { center?.delegate = self }

    func handle(_ dock: DockSnapshot, now: Date = .now) {
        guard isEnabled, let level = policy.level(after: dock.alert, at: now) else { return }
        post(Self.content(level: level, dock: dock))
    }

    func sendTest() {
        post(Self.content(level: .hot, dock: DockSnapshot(degrees: 46, sensorName: nil, alert: .hot), test: true))
    }

    static func content(level: AlertLevel, dock: DockSnapshot, test: Bool = false) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        let source = dock.sensorName ?? "Battery"
        let reading = dock.degrees.map { "\(source) is at \($0) °C. " } ?? "macOS reports heavy thermal pressure. "
        switch level {
        case .hot:
            content.title = test ? "Test: your Mac is running hot" : "Your Mac is running hot"
            content.body = reading + "Close demanding apps or let it cool; sustained heat wears the battery."
        default:
            content.title = "Your Mac is getting warm"
            content.body = reading + "Heat above 40 °C ages the battery faster."
        }
        content.sound = .default
        content.interruptionLevel = level == .hot ? .timeSensitive : .active
        return content
    }

    private func post(_ content: UNMutableNotificationContent) {
        guard let center else { return }
        Task {
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return }
            try? await center.add(UNNotificationRequest(identifier: "heat", content: content, trigger: nil))
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
