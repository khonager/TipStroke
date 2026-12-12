import Darwin
import Flutter
import UserNotifications

/// The app installs this delegate at launch so Cancel works even after termination.
public final class VaultResetNotice: NSObject, UNUserNotificationCenterDelegate {
    public static let shared = VaultResetNotice()
    private static let category = "TIPSTROKE_VAULT_RESET"
    private static let requestKey = "tipstroke.vault.reset.request"
    private let center = UNUserNotificationCenter.current()

    public func install() {
        center.delegate = self
    }

    private func identifier(_ token: String) -> String { "tipstroke.vault.reset." + token }
    private func uptime() -> Int64 {
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        return Int64(Double(mach_continuous_time()) * Double(timebase.numer) / Double(timebase.denom) / 1_000_000)
    }

    @discardableResult private func clear(_ token: String) -> Bool {
        guard UserDefaults.standard.string(forKey: Self.requestKey) == token else { return false }
        UserDefaults.standard.removeObject(forKey: Self.requestKey)
        center.removePendingNotificationRequests(withIdentifiers: [identifier(token)])
        center.removeDeliveredNotifications(withIdentifiers: [identifier(token)])
        return true
    }

    public func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                      withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.alert])
    }

    public func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                      withCompletionHandler done: @escaping () -> Void) {
        DispatchQueue.main.async {
        if response.notification.request.content.categoryIdentifier == Self.category,
           [UNNotificationDismissActionIdentifier, "TIPSTROKE_CANCEL_RESET"].contains(response.actionIdentifier),
           let token = response.notification.request.content.userInfo["token"] as? String {
            self.clear(token)
        }
        done()
        }
    }

    func handle(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        guard let token = call.arguments as? String else {
            result(FlutterError(code: "argument", message: "Missing recovery ID.", details: nil)); return
        }
        switch call.method {
        case "vaultResetCheck":
            if UserDefaults.standard.string(forKey: Self.requestKey) == token { result(uptime()) }
            else { result(nil) }
        case "vaultResetClear": result(clear(token))
        case "vaultResetStart":
            center.requestAuthorization(options: [.alert]) { allowed, _ in
                guard allowed else {
                    DispatchQueue.main.async { result(FlutterError(code: "notifications", message: "Allow notifications to start the 24-hour reset.", details: nil)) }
                    return
                }
                self.center.getNotificationCategories { current in
                    var categories = current.filter { $0.identifier != Self.category }
                    let action = UNNotificationAction(identifier: "TIPSTROKE_CANCEL_RESET", title: "Cancel reset", options: [])
                    categories.insert(UNNotificationCategory(identifier: Self.category, actions: [action], intentIdentifiers: [], options: [.customDismissAction]))
                    self.center.setNotificationCategories(categories)
                    let content = UNMutableNotificationContent()
                    content.title = "TipStroke vault passcode reset"
                    content.body = "A new passcode can be chosen after 24 hours. Cancel if this was unexpected."
                    content.categoryIdentifier = Self.category
                    content.userInfo = ["token": token]
                    DispatchQueue.main.async {
                        UserDefaults.standard.set(token, forKey: Self.requestKey)
                        self.center.add(UNNotificationRequest(identifier: self.identifier(token), content: content, trigger: nil)) { error in
                            DispatchQueue.main.async {
                                if let error {
                                    self.clear(token)
                                    result(FlutterError(code: "notifications", message: error.localizedDescription, details: nil))
                                } else { result(self.uptime()) }
                            }
                        }
                    }
                }
            }
        default: result(FlutterMethodNotImplemented)
        }
    }
}
