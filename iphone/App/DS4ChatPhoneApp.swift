import DS4Link
import SwiftUI
import UIKit

@main
struct DS4ChatPhoneApp: App {
    @State private var phone = Phone()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView().environment(phone).tint(.accent)
                .onChange(of: phase, initial: true) { _, p in
                    // iOS stops the connection in the background anyway: better to close it.
                    if p == .active { phone.client?.start() } else if p == .background { phone.client?.stop() }
                }
        }
    }
}

/// The Mac this iPhone is paired with, if any.
@MainActor @Observable
final class Phone {
    private(set) var client: MacClient?

    init() {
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

    func forget() {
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
