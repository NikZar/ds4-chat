import DS4Link
import Foundation
import LocalAuthentication

extension DemoMac {
    /// The invented Mac of "Try Without a Mac".
    static func make() -> DemoMac {
        DemoMac(Texts(
            mac: String(localized: "Demo Mac"), website: String(localized: "Website"), trip: String(localized: "Trip to Lisbon"),
            menuChat: String(localized: "The menu on small screens"),
            menuAsked: String(localized: "On my phone the menu of the site goes off the screen. Can you fix it?"),
            menuFound: String(localized: "Found it: the menu is always **960 pixels** wide. I have let it wrap on small screens. Now I would like to run the tests."),
            menuTested: String(localized: "Both tests pass: the menu now fits even the smallest iPhone."),
            tideChat: String(localized: "Why are there tides?"),
            tideAsked: String(localized: "Why are there two high tides a day?"),
            tideAnswer: String(localized: "The Moon pulls the water on the near side more than the Earth, and the Earth more than the water on the far side. So the sea rises on **both sides**, and as the Earth turns you pass through each of them about once a day."),
            tripChat: String(localized: "Three days in Lisbon"),
            tripAsked: String(localized: "Plan three quiet days in Lisbon."),
            tripAnswer: String(localized: "1. **Alfama** on foot, and the river at sunset.\n2. **Belém**: the monastery early, then the gardens.\n3. **Sintra** by train, with only one palace."),
            chatReply: String(localized: "This is the demo, so no model reads your message: this reply was written beforehand. With your Mac, the answer comes from the model that runs on it, and nothing goes to a server."),
            commandReply: String(localized: "This is the demo: the files are invented and nothing was run. With your Mac, the command runs in the project's isolated environment, never on the Mac itself."),
            siteReply: String(localized: "This is the demo, so I did not really open the site. With your Mac, the agent reads only the sites you allow."),
            declined: String(localized: "All right, I will not do it. Tell me how you prefer to go on.")))
    }
}

/// Nothing to protect here, but the yes asks for Face ID as with a real Mac.
struct DemoKeys: PhoneKeys {
    var sessionKey: Data { Data() }
    var approvalKey: Data { Data() }
    func signSession(_: Data) async throws -> Data { Data() }
    func signApproval(_: Data) async throws -> Data {
        let c = LAContext()
        // An iPhone without a passcode can try the demo too.
        if c.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) {
            try await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: String(localized: "Allow this in the demo"))
        }
        return Data()
    }
}
