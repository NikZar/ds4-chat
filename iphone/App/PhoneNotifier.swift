import DS4Link
import UIKit
import UserNotifications

/// Like on the Mac: tells the user, while they are elsewhere, that the agent
/// needs an answer or has finished. Only names go in, never a command. iOS lets
/// the app listen for about half a minute after it leaves the screen.
@MainActor
final class PhoneNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let questions = "notifiesQuestions", end = "notifiesEnd"
    private static let question = "question"
    private let center = UNUserNotificationCenter.current()
    private var asked: UUID?, working: UUID?
    private var isAway = false
    private var time = UIBackgroundTaskIdentifier.invalid
    private weak var client: MacClient?
    var open: (UUID) -> Void = { _ in }

    override init() {
        super.init()
        UserDefaults.standard.register(defaults: [Self.questions: true, Self.end: true])
        center.delegate = self
    }

    static var isOn: Bool { UserDefaults.standard.bool(forKey: questions) || UserDefaults.standard.bool(forKey: end) }
    /// iOS asks the user only the first time.
    static func askPermission() async { if isOn { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) } }
    static func isDenied() async -> Bool { await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied }

    func follow(_ c: MacClient?) {
        client = c
        asked = c?.state.question?.id; working = c?.state.active
        if let c { watch(c) }
    }

    /// Observation reports a change before it happens, so read on the next turn.
    private func watch(_ c: MacClient) {
        withObservationTracking { _ = (c.state, c.status) } onChange: { [weak self, weak c] in
            Task { @MainActor in
                guard let self, let c, c === self.client else { return }
                self.look(c)
                self.watch(c)
            }
        }
    }

    private func look(_ c: MacClient) {
        // Losing the Mac is not an answer.
        guard c.status == .connected else { return }
        let q = c.state.question
        if q?.id != asked {
            asked = q?.id
            remove([Self.question])
            if let q, UserDefaults.standard.bool(forKey: Self.questions) { show(Self.question, String(localized: "The agent is waiting for your answer"), q.chat, c) }
        }
        if let w = working, w != c.state.active, UserDefaults.standard.bool(forKey: Self.end) { show(w.uuidString, String(localized: "The agent has finished"), w, c) }
        working = c.state.active
        if isAway, working == nil, !c.isAsking { leave() }
    }

    private func show(_ name: String, _ title: String, _ chat: UUID, _ c: MacClient) {
        guard isAway, !c.isDemo, let x = c.state.chats.first(where: { $0.id == chat }) else { return }
        let n = UNMutableNotificationContent()
        n.title = title
        n.subtitle = c.state.projects.first { $0.id == x.project }?.title ?? ""
        n.body = x.title
        n.sound = .default
        n.threadIdentifier = chat.uuidString
        n.userInfo = ["chat": chat.uuidString]
        center.add(UNNotificationRequest(identifier: name, content: n, trigger: nil))
    }

    private func remove(_ names: [String]) { center.removeDeliveredNotifications(withIdentifiers: names) }

    // MARK: On and off the screen

    func cameBack() {
        isAway = false
        endTime()
        center.removeAllDeliveredNotifications()
        client?.start()
    }

    /// Keeps listening while the agent works, as long as iOS allows.
    func wentAway() {
        isAway = true
        guard Self.isOn, let client, client.status == .connected, client.state.active != nil || client.isAsking, client.state.question == nil else { leave(); return }
        guard time == .invalid else { return }
        time = UIApplication.shared.beginBackgroundTask { [weak self] in MainActor.assumeIsolated { self?.leave() } }
    }

    private func leave() {
        client?.stop()
        endTime()
    }

    private func endTime() {
        guard time != .invalid else { return }
        UIApplication.shared.endBackgroundTask(time)
        time = .invalid
    }

    /// iOS calls this on the main thread and wants its answer there: the async
    /// form of this method answers from another one, and the app crashes.
    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive r: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let info = r.notification.request.content.userInfo
        // Ours, or one that came through iCloud.
        if let id = (info["chat"] as? String).flatMap(UUID.init) ?? CloudSubscriptions.chat(in: info) { MainActor.assumeIsolated { open(id) } }
        done()
    }
}
