import DS4Link
import SwiftUI
import UIKit

@main
struct DwarfshellPhoneApp: App {
    @State private var phone = Phone()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView().environment(phone).tint(.accent)
                .onChange(of: phase, initial: true) { _, p in
                    if p == .active { phone.notifier.cameBack() } else if p == .background { phone.notifier.wentAway() }
                }
        }
    }
}

/// The Mac this iPhone is paired with, if any.
@MainActor @Observable
final class Phone {
    private(set) var client: MacClient? { didSet { notifier.follow(client) } }
    /// The chat a notification was about.
    var wanted: UUID?
    @ObservationIgnored let notifier = PhoneNotifier()

    /// Nil without iCloud.
    let cloud = CloudSubscriptions()

    init() {
        notifier.open = { [weak self] in self?.wanted = $0 }
        guard let keys = EnclaveKeys.load(), let mac = Vault.read("mac").flatMap({ try? JSONDecoder().decode(PairedMac.self, from: $0) }) else { return }
        use(mac, keys)
    }

    private func use(_ mac: PairedMac, _ keys: EnclaveKeys) {
        let c = MacClient(mac, keys: keys)
        c.onChange = { if let d = try? JSONEncoder().encode($0) { try? Vault.write(d, "mac") } }
        client = c
    }

    func pair(_ code: PairingCode) async throws {
        let keys = try EnclaveKeys.make()
        let mac = try await MacClient.pair(code, name: UIDevice.current.name, keys: keys)
        try keys.keep()
        try Vault.write(JSONEncoder().encode(mac), "mac")
        use(mac, keys)
        client?.start()
    }

    /// Lasts until the user leaves it or the app closes. Nothing of it is saved.
    func startDemo() {
        client = MacClient(demo: .make(), keys: DemoKeys())
        client?.start()
    }

    /// Also at every start: a subscription may not have been possible before.
    func updateNotices() {
        guard let client, !client.isDemo else { return }
        let d = UserDefaults.standard
        cloud?.update(questions: d.bool(forKey: PhoneNotifier.questions), end: d.bool(forKey: PhoneNotifier.end))
    }

    func forget() {
        if client?.isDemo == true { client?.stop(); client = nil; return }
        cloud?.update(questions: false, end: false)
        client?.stop()
        client = nil
        Vault.remove("mac"); Vault.remove("keys")
    }
}

struct RootView: View {
    @Environment(Phone.self) private var phone

    var body: some View {
        if let c = phone.client { HomeView().environment(c) } else { WelcomeView() }
    }
}

extension ShapeStyle where Self == Color {
    /// The colours of the Mac app, with the same meaning.
    static var accent: Color { Color(red: 0.07, green: 0.45, blue: 0.84) }
    static var waiting: Color { Color(red: 0.76, green: 0.34, blue: 0.05) }
}
