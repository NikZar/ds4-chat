import Foundation

/// Up to 0.15 the app was "DS4 Chat". macOS keeps the preferences by bundle
/// identifier, so the first time they are copied from the old one.
enum FormerName {
    static func bringPreferences(from old: String = "local.ds4chat", to defaults: UserDefaults = .standard) {
        let done = "broughtFromDS4Chat"
        guard !defaults.bool(forKey: done) else { return }
        for (k, v) in defaults.persistentDomain(forName: old) ?? [:] where defaults.object(forKey: k) == nil { defaults.set(v, forKey: k) }
        defaults.set(true, forKey: done)
    }
}
