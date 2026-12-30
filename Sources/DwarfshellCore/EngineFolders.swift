import Foundation

/// Where ds4 and its model are, or will be, on this Mac. It only looks at the disk:
/// `folder` is what the user chose, empty for the ds4 that comes with the app.
public struct EngineFolders: Sendable {
    /// The app itself: a ds4 next to any folder that contains it is found by itself.
    let app: URL
    /// The ds4 inside the app. Nil if the app was built without it.
    public let included: URL?
    /// Where the first steps put ds4.
    public let stack: URL
    /// The data folder of the app.
    let support: URL

    public init(app: URL, included: URL?, stack: URL, support: URL) {
        self.app = app; self.included = included; self.stack = stack; self.support = support
    }

    static func hasServer(_ f: URL) -> Bool { FileManager.default.isExecutableFile(atPath: f.appending(path: "ds4-server").path) }

    public static func included(in resources: URL) -> URL? {
        let f = resources.appending(path: "ds4")
        return hasServer(f) ? f : nil
    }

    /// Next to the code of the app, or in the folder that the guide names.
    public static func stack(of app: URL) -> URL {
        var u = app
        while u.path != "/" {
            u.deleteLastPathComponent()
            if FileManager.default.fileExists(atPath: u.appending(path: "Sources/DwarfshellMac").path) { return u.deletingLastPathComponent() }
        }
        return URL.homeDirectory.appending(path: "ds4-stack")
    }

    /// Next to the ds4 that comes with the app, another one is worth it only for its model.
    private func isUseful(_ f: URL) -> Bool { Self.hasServer(f) && (included == nil || SetupStatus.modelBytes(in: f) > 0) }

    /// Look for a ds4 checkout next to any folder that contains the app, then where the first steps put it.
    public func find() -> String? {
        var u = app
        while u.path != "/" {
            u.deleteLastPathComponent()
            let f = u.appending(path: "ds4")
            if isUseful(f) { return f.path }
        }
        let f = stack.appending(path: "ds4")
        return isUseful(f) ? f.path : nil
    }

    /// A folder that the user chose wins, as long as ds4 is there.
    public func usesIncluded(_ folder: String) -> Bool { included != nil && (folder.isEmpty || !Self.hasServer(URL(filePath: folder))) }
    public func engine(_ folder: String) -> URL? { usesIncluded(folder) ? included : folder.isEmpty ? nil : URL(filePath: folder) }
    /// Where the model is, or will be. The app itself cannot hold it: an update replaces the app.
    public func model(_ folder: String) -> URL {
        usesIncluded(folder) ? support.appending(path: "Model") : folder.isEmpty ? stack.appending(path: "ds4") : URL(filePath: folder)
    }
    public func lacksModel(_ folder: String) -> Bool { usesIncluded(folder) && SetupStatus.modelBytes(in: model(folder)) == 0 }
}
