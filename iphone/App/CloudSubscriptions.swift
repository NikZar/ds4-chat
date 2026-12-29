import CloudKit
import DS4Link
import UIKit

/// Asks the user's private iCloud to tell this iPhone of new notices, also with
/// the app closed. They belong to the user, so two iPhones share the choice.
@MainActor @Observable
final class CloudSubscriptions {
    /// Who the user is for this app alone, to compare with the Mac's.
    private(set) var user: String?
    private(set) var isReady = false
    @ObservationIgnored private let container: CKContainer
    @ObservationIgnored private var last: Task<Void, Never>?

    /// Nil in an app built without iCloud: see Signing.xcconfig.
    init?() {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "CloudContainer") as? String, !id.isEmpty else { return nil }
        #if targetEnvironment(simulator)
        return nil
        #else
        container = CKContainer(identifier: id)
        #endif
    }

    /// One at a time, so that the latest choice wins.
    func update(questions: Bool, end: Bool) {
        let before = last
        last = Task {
            await before?.value
            isReady = await apply([.question: questions, .end: end])
        }
    }

    private func apply(_ wanted: [Notice: Bool]) async -> Bool {
        do {
            guard try await container.accountStatus() == .available else { user = nil; return false }
            user = try await container.userRecordID().recordName
            UIApplication.shared.registerForRemoteNotifications()
            let on = Notice.allCases.filter { wanted[$0] == true }, off = Notice.allCases.filter { wanted[$0] != true }
            // Before the Mac has turned it on, the kinds of record do not exist: it is tried again later.
            let done = try await container.privateCloudDatabase.modifySubscriptions(saving: on.map(subscription), deleting: off.map(\.rawValue))
            for r in done.saveResults.values { _ = try r.get() }
            return true
        } catch { return false }
    }

    private func subscription(_ n: Notice) -> CKSubscription {
        let s = CKQuerySubscription(recordType: n.rawValue, predicate: NSPredicate(value: true), subscriptionID: n.rawValue, options: .firesOnRecordCreation)
        let i = CKSubscription.NotificationInfo()
        // Keys of Localizable.xcstrings: iOS writes them in the language of the phone.
        i.alertLocalizationKey = switch n {
        case .question: "The agent is waiting for your answer"
        case .end: "The agent has finished"
        }
        i.soundName = "default"
        s.notificationInfo = i
        return s
    }

    nonisolated static func chat(in info: [AnyHashable: Any]) -> UUID? {
        guard let n = CKNotification(fromRemoteNotificationDictionary: info) as? CKQueryNotification, let r = n.recordID else { return nil }
        return Notice.chat(record: r.recordName)
    }
}
