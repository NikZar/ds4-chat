import AppKit

/// The language of the app. macOS keeps one per app, which the user can also
/// set in System Settings. It is read at launch, so a change needs a restart.
/// Dates and numbers always follow the region of the Mac.
@MainActor
enum AppLanguage {
    /// Whatever translations the app was built with. English is first: it is
    /// used when none of the user's languages is here.
    static let all = Bundle.main.localizations.filter { $0 != "Base" }.sorted { $0 == "en" || ($1 != "en" && name($0) < name($1)) }
    static let running = Bundle.main.preferredLocalizations.first ?? "en"

    static func name(_ l: String) -> String {
        let own = Locale(identifier: l)
        return own.localizedString(forLanguageCode: l)?.capitalized(with: own) ?? l
    }

    private static let key = "AppleLanguages"

    /// Nil follows the Mac.
    static var chosen: String? {
        get {
            guard let id = Bundle.main.bundleIdentifier, let l = UserDefaults.standard.persistentDomain(forName: id)?[key] as? [String] else { return nil }
            return Bundle.preferredLocalizations(from: all, forPreferences: l).first
        }
        set {
            if let newValue { UserDefaults.standard.set([newValue], forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }

    static var ofTheMac: String {
        let l = CFPreferencesCopyValue(key as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String]
        return Bundle.preferredLocalizations(from: all, forPreferences: l ?? []).first ?? "en"
    }

    /// Quits as usual, so that the engine saves its cache, then opens again.
    static func restart() {
        let p = Process()
        p.executableURL = URL(filePath: "/bin/sh")
        p.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open "$2""#, "sh", "\(ProcessInfo.processInfo.processIdentifier)", Bundle.main.bundlePath]
        do { try p.run(); NSApp.terminate(nil) } catch { NSApp.presentError(error) }
    }
}
