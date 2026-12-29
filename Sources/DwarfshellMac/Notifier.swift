import AppKit
import DwarfshellCore
import UserNotifications

/// Tells the user, while they are in another app, that the agent needs an answer
/// or has finished. Only the chat's name goes in: a notification can show on
/// the locked screen, and a command must be approved where it is seen in full.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private static let question = "question", chat = "chat"
    private let model: AppModel
    private let center = UNUserNotificationCenter.current()
    private var asked: ChatEngine.Question?

    init(_ model: AppModel) {
        self.model = model
        super.init()
        center.delegate = self
        model.onFinished = { [weak self] in self?.finished($0) }
        follow()
        // Not over the first steps: they ask when they end.
        if model.welcomePage == nil, model.notifiesQuestions || model.notifiesEnd { Task { await Self.askPermission() } }
    }

    /// macOS asks the user only the first time.
    static func askPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    static func isDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    static func openSystemSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")!)
    }

    /// Observation reports a change before it happens, so read on the next turn.
    private func follow() {
        let new = withObservationTracking { model.engine.question } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
        guard new != asked else { return }
        asked = new
        // The question may have been answered, or have expired.
        remove([Self.question])
        if let new, model.notifiesQuestions {
            show(Self.question, String(localized: "The agent is waiting for your answer"), new.conversation)
        }
    }

    private func finished(_ id: UUID) {
        guard model.notifiesEnd, let c = model.engine.conversation(id) else { return }
        show(id.uuidString, c.messages.last?.error == nil ? String(localized: "The agent has finished") : String(localized: "The agent stopped because of a problem"), id)
    }

    private func show(_ name: String, _ title: String, _ id: UUID) {
        guard !NSApp.isActive, let c = model.engine.conversation(id) else { return }
        let n = UNMutableNotificationContent()
        n.title = title
        n.subtitle = c.project.map(model.title) ?? ""
        n.body = c.title
        n.sound = .default
        n.threadIdentifier = id.uuidString
        n.userInfo = [Self.chat: id.uuidString]
        center.add(UNNotificationRequest(identifier: name, content: n, trigger: nil))
    }

    private func remove(_ names: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: names)
        center.removeDeliveredNotifications(withIdentifiers: names)
    }

    /// The user is back: the window says it all.
    func clear() { center.removeAllDeliveredNotifications() }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard let s = r.notification.request.content.userInfo["chat"] as? String, let id = UUID(uuidString: s) else { return }
        await open(id)
    }

    private func open(_ id: UUID) {
        model.show(id)
        NSApp.activate()
        let window = NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true }
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.makeKeyAndOrderFront(nil)
    }
}
