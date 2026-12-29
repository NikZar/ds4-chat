import CloudKit
import DwarfshellCore
import DS4Link
import Observation
import os

/// Tells the paired iPhones that are not connected, through the user's private
/// iCloud. See `Notice` for the little that goes in.
@MainActor @Observable
final class CloudNotices {
    enum Status: Equatable { case checking, on, noAccount, failed }

    private(set) var status = Status.checking
    /// Who the user is for this app alone: the phone compares it with its own.
    private(set) var user: String?
    @ObservationIgnored private let container: CKContainer
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var sending: Task<Void, Never>?
    private static let log = Logger(subsystem: "it.zarzani.niko.dwarfshell", category: "iCloud")

    /// The container in the signature. Without it CloudKit would stop the app,
    /// so an app built without a developer account has no `CloudNotices`.
    init?() {
        guard let task = SecTaskCreateFromSelf(nil),
              let ids = SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-container-identifiers" as CFString, nil) as? [String],
              let id = ids.first else { return nil }
        container = CKContainer(identifier: id)
    }

    func check() async {
        do {
            guard try await container.accountStatus() == .available else { status = .noAccount; user = nil; return }
            user = try await container.userRecordID().recordName
            try await prepare()
            status = .on
        } catch {
            Self.log.error("check: \(error.localizedDescription, privacy: .public)")
            status = .failed
        }
    }

    /// A phone can ask to be told of a kind of record only once one has existed.
    private func prepare() async throws {
        let key = "cloudPrepared." + (user ?? "")
        guard !defaults.bool(forKey: key) else { return }
        let all = Notice.allCases.map { CKRecord(recordType: $0.rawValue) }
        for (_, r) in try await container.privateCloudDatabase.modifyRecords(saving: all, deleting: []).saveResults { _ = try r.get() }
        _ = try? await container.privateCloudDatabase.modifyRecords(saving: [], deleting: all.map(\.recordID))
        defaults.set(true, forKey: key)
    }

    /// Each notice takes the place of the one before, so nothing piles up.
    func send(_ n: Notice, chat: UUID) {
        let before = sending
        sending = Task {
            await before?.value
            if status != .on { await check() }
            guard status == .on else { return }
            let r = CKRecord(recordType: n.rawValue, recordID: .init(recordName: Notice.record(chat: chat)))
            let old = (defaults.stringArray(forKey: "cloudNotices") ?? []).map { CKRecord.ID(recordName: $0) }
            do {
                let done = try await container.privateCloudDatabase.modifyRecords(saving: [r], deleting: old, atomically: false)
                _ = try done.saveResults[r.recordID]?.get()
                defaults.set([r.recordID.recordName], forKey: "cloudNotices")
            } catch {
                Self.log.error("send: \(error.localizedDescription, privacy: .public)")
                // The next one checks the account again.
                status = .failed
            }
        }
    }
}
