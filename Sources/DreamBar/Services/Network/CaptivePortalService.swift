import Foundation
import UserNotifications

final class CaptivePortalService: ObservableObject {

    @Published var isClear: Bool = true

    private let checkURL = URL(string: "http://captive.apple.com/hotspot-detect.html")!
    private var timer: Timer?
    private var previouslyClear: Bool = true

    var statusText: String { isClear ? "Clear" : "Captive Portal" }

    // UNUserNotificationCenter requires a proper .app bundle; skip when running unbundled
    private var notificationsEnabled: Bool {
        Bundle.main.bundleIdentifier != nil
    }

    init() {
        if notificationsEnabled {
            UNUserNotificationCenter.current()
                .requestAuthorization(options: [.alert, .sound]) { _, _ in }
        }
        check()
        timer = Timer.commonScheduled(interval: 30, repeats: true) { [weak self] in
            self?.check()
        }
    }

    deinit { timer?.invalidate() }

    private func check() {
        var request = URLRequest(url: checkURL)
        request.timeoutInterval = 10
        request.httpShouldHandleCookies = false

        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let session = URLSession(configuration: config)

        session.dataTask(with: request) { [weak self] data, _, _ in
            guard let self else { return }
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let clear = body.contains("Success")
            DispatchQueue.main.async {
                let wasClear = self.previouslyClear
                self.isClear = clear
                self.previouslyClear = clear
                // Notify only when transitioning from clear → captive portal
                if wasClear && !clear {
                    self.sendCaptivePortalNotification()
                }
            }
        }.resume()
    }

    private func sendCaptivePortalNotification() {
        guard notificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "Captive Portal Detected"
        content.body  = "This network requires sign-in. Open your browser to authenticate."
        content.sound = .default

        let request = UNNotificationRequest(identifier: "captive-portal-\(Date().timeIntervalSince1970)",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
