import DwarfshellCore
import DS4Link
import Foundation

/// Decides when a phone has to be told through iCloud: only one that is not
/// connected, because a connected one hears by itself.
@MainActor
final class PhoneNotices {
    private let model: AppModel
    private var told: String?

    init?(_ model: AppModel) {
        guard model.cloud != nil else { return nil }
        self.model = model
        model.onFinishedForPhones = { [weak self] in self?.finished($0) }
        follow()
        watchChoice()
    }

    private var needed: Bool {
        model.allowsPhones && model.notifiesPhones && Notice.isNeeded(paired: Set(model.remote.phones.map(\.id)), connected: model.remote.connected)
    }

    /// The account matters only once the user wants the notices.
    private func watchChoice() {
        let on = withObservationTracking { model.allowsPhones && model.notifiesPhones } onChange: { [weak self] in Task { @MainActor in self?.watchChoice() } }
        if on { Task { await model.cloud?.check() } }
    }

    /// Also when a phone leaves with the question still open.
    private func follow() {
        let (question, needed) = withObservationTracking { (model.engine.question, self.needed) } onChange: { [weak self] in Task { @MainActor in self?.follow() } }
        guard let question else { told = nil; return }
        guard needed, told != question.id else { return }
        told = question.id
        model.cloud?.send(.question, chat: question.conversation)
    }

    private func finished(_ id: UUID) { if needed { model.cloud?.send(.end, chat: id) } }
}
