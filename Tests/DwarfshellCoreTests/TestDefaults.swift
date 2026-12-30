import Foundation

/// Preferences of their own for a test, kept in a temporary folder that goes away with them. macOS takes a path
/// as the name of some preferences: with a plain name it would leave a file among those of the Mac at every run.
struct TestDefaults {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "dwarfshell-tests-\(UUID().uuidString)")
    private var name: String { folder.appending(path: "settings").path }

    /// The same preferences each time, as two starts of the app would find them.
    var defaults: UserDefaults {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return UserDefaults(suiteName: name)!
    }

    func forget() {
        UserDefaults(suiteName: name)?.removePersistentDomain(forName: name)
        try? FileManager.default.removeItem(at: folder)
    }
}
