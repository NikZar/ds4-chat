#if SHOTS
import AppKit
import SwiftUI
import DwarfshellCore

/// Makes the pictures of the documentation. Built only by `docs/shots/shots.sh`, never in the app
/// that people download. It drives the real app through a list of scenes and saves its own window:
/// the chats, the stores and the commands are the real ones, the model is `docs/shots/ds4-server`.
@MainActor
enum Shots {
    private static let env = ProcessInfo.processInfo.environment
    /// Data, caches and the stand-in for ds4: never the folders of the user.
    static let work = URL(filePath: env["DWARFSHELL_SHOTS"] ?? NSTemporaryDirectory() + "dwarfshell-shots")
    /// Where the pictures go.
    private static let out = URL(filePath: env["DWARFSHELL_SHOTS_OUT"] ?? work.appending(path: "out").path)
    /// The folder of the light project. Its path shows in the pictures.
    private static let folder = URL(filePath: env["DWARFSHELL_SHOTS_FOLDER"] ?? "/Users/Shared/Dwarfshell Demo/Portfolio")
    /// Also an isolated project, made in the virtual machine and deleted at the end.
    private static let isolated = env["DWARFSHELL_SHOTS_VM"] != nil
    private static let size = NSSize(width: 1320, height: 860)
    /// In the pictures of the guide, on whatever screen they are made: all of them have to agree. It is the room there is on a MacBook Pro of 16 inches.
    private static let pictured = NSSize(width: 1728, height: 1018)

    static func run(_ model: AppModel) async {
        setvbuf(stdout, nil, _IONBF, 0)
        do {
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            try await scenes(model)
            print("SHOTS done")
        } catch { print("SHOTS failed: \(error)") }
        _ = await model.engine.sessions.stopAll()
        await model.engine.shutdown()
        await Task.detached { [light = model.light] in light.endEverything() }.value
        exit(0)
    }

    // MARK: Scenes

    private static func scenes(_ m: AppModel) async throws {
        try await until(60, "the window") { window != nil }
        window?.setFrame(NSRect(origin: NSPoint(x: 60, y: 60), size: size), display: true)
        NSApp.activate()

        if env["DWARFSHELL_SHOTS_CHECKS"] == "settings" { return try await settingsChecks(m) }

        // The first steps, as a new user sees them.
        m.openWelcome(.why)
        try await shot("welcome", resizes: false)
        // The choice of the model, as on a Mac that has none yet.
        try await until(60, "the model") { if case .ready = m.engine.server.state { true } else { false } }
        let link = m.modelFolder.appending(path: "ds4flash.gguf"), aside = m.modelFolder.appending(path: "aside.gguf")
        try FileManager.default.moveItem(at: link, to: aside)
        m.lookAtSetup()
        m.openWelcome(.engine)
        m.showsOtherModels = true
        try await shot("welcome-models", resizes: false)
        m.showsOtherModels = false
        try FileManager.default.moveItem(at: aside, to: link)
        m.lookAtSetup()
        m.openWelcome(.projects)
        try await shot("welcome-projects", resizes: false)
        m.endWelcome()
        try await until(60, "the model") { if case .ready = m.engine.server.state { true } else { false } }

        // Chats without a project.
        for text in ["A sourdough schedule for a loaf on Sunday morning", "A gift for Marta, who draws"] { try await ask(m, text) }
        try await ask(m, "When is low tide best for looking at tide pools?")
        m.showsPanel = false
        try await shot("chat")

        // A light project: every command asks.
        m.namesFirstProject = true
        try await shot("new-project")
        m.namesFirstProject = false
        try await pause(0.6)
        m.createProject(ProjectLook(title: "Portfolio", icon: "jelly:palette", color: .purple), folder: try m.checkFolder(folder), opens: true)
        try await until(120, "the light project") { m.setup.state("portfolio") == .ready }
        m.show(.activity)
        try await ask(m, "Make a page that shows my photos in a grid.", stops: ["command": 0, "site": 0, "program": 4])
        try await shot("project")
        // The drawing under the project's name, with the note of the part under the pointer.
        Pictured.shared.piece = .place
        try await shot("panel-status")
        Pictured.shared.piece = nil
        for s in [ProjectSection.files, .versions, .programs] {
            m.show(s)
            try await shot("panel-\(s.rawValue)")
        }
        m.show(.activity)
        // Not for the guide: how the panel stands in lower windows, to look at after a change of its layout. Then nothing else is made.
        if env["DWARFSHELL_SHOTS_CHECKS"] != nil {
            try await check("check-activity")
            window?.setFrame(NSRect(origin: NSPoint(x: 60, y: 60), size: size), display: true)
            // With the screen locked the window comes here wider than asked. After this one jump a reply was seen one line short,
            // and whole after the next change of size: look at it here.
            try await check("check-activity-narrower")
            for height in [720.0, 640, 480] {
                window?.setFrame(NSRect(origin: NSPoint(x: 60, y: 60), size: NSSize(width: size.width, height: height)), display: true)
                try await check("check-low-\(Int(height))")
            }
            m.show(.programs)
            try await check("check-low-programs")
            // The window of a section, opened as its button does.
            window?.setFrame(NSRect(origin: NSPoint(x: 60, y: 60), size: size), display: true)
            Pictured.shared.opens = true
            try await until(20, "the window of the section") { other != nil }
            try await check("check-window-programs", of: other)
            other?.close()
            // A site that was blocked, handed over from "Activity" to the field of "Firewall".
            m.showSites(adding: "example.org")
            try await check("check-sites-handed")
            return
        }
        try await ask(m, "How big is each photo?")
        try await shot("hero")
        m.appearance = .dark
        try await shot("hero-dark")
        m.appearance = .light

        if isolated { try await isolatedScenes(m) }

        // The settings.
        for (page, name) in [(SettingsPage.look, "look"), (.work, "work"), (.model, "model"), (.phone, "phone"), (.space, "space"), (.health, "status")] {
            m.openSettings(page)
            if page == .health { await m.checkHealth() }
            try await shot("settings-\(name)")
        }
        m.openSettings(.model)
        m.addsModel = true
        try await shot("add-model")
        m.addsModel = false
        try await pause(0.6)
        m.closeSettings()
    }

    /// Every page of the settings, and what shows only at times: the bar of what waits for a restart, a file of directions, the dark look.
    private static func settingsChecks(_ m: AppModel) async throws {
        m.endWelcome()
        try await until(60, "the model") { if case .ready = m.engine.server.state { true } else { false } }
        // A project is open: "Memory and disk" has a row about it, which must count this version.
        m.createProject(ProjectLook(title: "Portfolio", icon: "jelly:palette", color: .purple), folder: try m.checkFolder(folder), opens: true)
        try await until(120, "the light project") { m.setup.state("portfolio") == .ready }
        _ = try await m.places.snapshot("portfolio")
        for (page, name) in [(SettingsPage.look, "look"), (.notifications, "notifications"), (.phone, "phone"), (.model, "model"), (.work, "work"), (.space, "space"), (.health, "status"), (.info, "info")] {
            m.openSettings(page)
            if page == .health { await m.checkHealth() }
            if page == .space { await m.space.measure() }
            try await check("check-settings-\(name)")
        }
        // Hidden with the settings, it stays hidden with the chats, and the other way round.
        m.openSettings(.look)
        UserDefaults.standard.set(false, forKey: "showsSidebar")
        try await check("check-settings-look-no-sidebar")
        m.closeSettings()
        try await check("check-settings-chats-no-sidebar")
        m.openSettings(.look)
        try await check("check-settings-look-again-no-sidebar")
        UserDefaults.standard.set(true, forKey: "showsSidebar")
        m.appearance = .dark
        try await check("check-settings-look-dark")
        m.appearance = .light
        if let w = window {
            let frame = w.frame
            w.setContentSize(CGSize(width: 680, height: 760))
            try await check("check-settings-look-narrow")
            w.setFrame(frame, display: true)
        }
        try await spaceChecks(m)
        m.openSettings(.model)
        m.context = 65_536
        m.tuning.power = 60
        m.tuning.steering = 0.5
        m.tuning.steeringFile = "/Users/Shared/Dwarfshell Demo/terse.f32"
        try await check("check-settings-model-waits")
        m.appearance = .dark
        try await check("check-settings-model-dark")
        guard m.canUndoModel else { throw Failure("the model page cannot go back") }
        m.undoModel()
        guard !m.needsApply, m.context == 32_768, m.tuning == ModelTuning() else { throw Failure("the model page did not go back") }
        try await check("check-settings-model-undone")
        m.openSettings(.health)
        try await check("check-settings-status-dark")
    }

    /// The drawing of the memory and the disk in the states that the virtual machine of this Mac may not be in, and the narrowest window.
    private static func spaceChecks(_ m: AppModel) async throws {
        m.openSettings(.space)
        if let w = window {
            let frame = w.frame
            w.setContentSize(CGSize(width: 680, height: 760))
            try await check("check-settings-space-narrow")
            w.setFrame(frame, display: true)
        }
        Pictured.shared.space = .disk
        m.appearance = .dark
        try await check("check-settings-space-dark")
        m.appearance = .light
        Pictured.shared.space = nil
        let gib = 1 << 30
        let off = Space(size: SpaceSize(memory: 4, disk: 30, programs: nil), isOn: false, occupied: 8 * gib, macFree: 41_000_000_000, macMemory: 48 * gib)
        var full = Space(size: SpaceSize(memory: 4, disk: 30, programs: 12), isOn: true, occupied: 28 * gib, macFree: 41_000_000_000, macMemory: 48 * gib)
        full.memory = .init(free: 2 * gib, total: 4 * gib); full.disk = .init(free: 2 * gib, total: 30 * gib); full.programs = .init(free: 12 * gib, total: 12 * gib)
        let size: LocalizedStringResource = "\(34) GB, all in memory"
        let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1240, height: 860), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: Grid(horizontalSpacing: 30, verticalSpacing: 20) {
            GridRow {
                SpaceDrawing(space: off, modelSize: size, shown: nil, over: { _ in }, openModel: {})
                SpaceDrawing(space: nil, modelSize: nil, shown: .model, over: { _ in }, openModel: {})
            }
            GridRow {
                SpaceDrawing(space: full, modelSize: size, shown: .disk, over: { _ in }, openModel: {})
                SpaceDrawing(space: full, modelSize: size, shown: .programs, over: { _ in }, openModel: {}).environment(\.locale, Locale(identifier: "de"))
            }
        }.padding(20).background(.background))
        w.orderBack(nil)
        try await check("check-space-drawing", of: w)
        w.close()
    }

    /// An isolated project, in the real virtual machine. It is deleted at the end.
    private static func isolatedScenes(_ m: AppModel) async throws {
        m.openProject = nil
        m.newChat()
        m.createProject(ProjectLook(title: "Trip to Lisbon", icon: "🌊", color: .sky), opens: true)
        let name = "trip-to-lisbon"
        do { try await isolatedPictures(m, name) } catch {
            // Whatever went wrong, the project does not stay in the virtual machine.
            try? await m.deleteProject(name)
            throw error
        }
        try await m.deleteProject(name)
    }

    private static func isolatedPictures(_ m: AppModel, _ name: String) async throws {
        try await until(1500, "the isolated project") { m.setup.state(name) == .ready }
        m.show(.activity)
        try await ask(m, "What is the weather usually like in Lisbon in May? Save a few notes.", stops: ["site-isolated": 0])
        // The space of the virtual machine is measured when the drawing shows.
        try await pause(4)
        try await shot("isolated")
        Pictured.shared.piece = .way
        try await shot("isolated-status")
        Pictured.shared.piece = nil
        for s in [ProjectSection.sites, .keys] {
            m.show(s)
            try await shot("isolated-\(s.rawValue)")
        }
    }

    /// Writes in the open chat as the user would, and answers what the app asks.
    /// `stops` names the pictures to take: of the n-th command that asks, or of the first question about a site.
    private static func ask(_ m: AppModel, _ text: String, stops: [String: Int] = [:]) async throws {
        if m.current?.messages.isEmpty == false, m.current?.project == nil { m.newChat() }
        m.draft = text
        m.send()
        try await pause(0.5)
        var commands = 0, sites = 0
        let end = Date().addingTimeInterval(300)
        while !(m.engine.isAtRest && m.engine.activity == .idle) {
            if Date() > end { throw Failure("no end for: \(text)") }
            if let r = m.engine.siteRequests.first {
                if sites == 0 { for name in ["site", "site-isolated"] where stops[name] != nil { try await shot(name) } }
                sites += 1
                m.answer(r, .once)
            } else if m.engine.activity == .confirming, let p = m.engine.proposal {
                for (name, n) in stops where n == commands && !name.hasPrefix("site") { try await shot(name) }
                commands += 1
                m.engine.approve(p.id)
            }
            try await pause(0.2)
        }
        await m.engine.settle()
        try await pause(0.5)
    }

    // MARK: The picture

    private static var other: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix(SectionWindow.id) == true && $0.isVisible } }
    private static var window: NSWindow? { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("main") == true && $0.isVisible } }

    private typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    /// An app may always draw its own windows. The call is no longer in the headers, but it is the
    /// only one that needs no permission to record the screen.
    private static let capture: Capture? = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage").map { unsafeBitCast($0, to: Capture.self) }

    private static func image(of w: NSWindow, shadow: Bool) -> CGImage? {
        capture?(.null, 1 << 3, UInt32(w.windowNumber), shadow ? 0 : 1)?.takeRetainedValue()
    }

    /// What the window holds, drawn by the app itself and not taken from the screen: plainer than a picture of the window, with no
    /// shadow and no see-through parts, but it comes out also with the screen locked.
    private static func check(_ name: String, of w: NSWindow? = nil) async throws {
        try await pause(1.2)
        guard let view = (w ?? window)?.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw Failure("no view for \(name)") }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { throw Failure("no file for \(name)") }
        try png.write(to: out.appending(path: "\(name).png"))
        print("SHOTS \(name) \(rep.pixelsWide)x\(rep.pixelsHigh)")
    }

    /// Puts the window in front, at its size. The system refuses that to an app while another one is in use, unless `open` asks.
    /// A window behind has grey buttons and unread marks.
    private static func toFront(resizes: Bool) async throws {
        NSApp.activate()
        try await pause(0.2)
        if !NSApp.isActive {
            _ = try? Process.run(URL(filePath: "/usr/bin/open"), arguments: [Bundle.main.bundlePath])
            for _ in 0..<30 where !NSApp.isActive { try await pause(0.1) }
        }
        window?.makeKeyAndOrderFront(nil)
        // Someone at the Mac, or the system, may have given it another size.
        if resizes, let w = window, w.frame.size != pictured { w.setFrame(NSRect(origin: w.screen?.visibleFrame.origin ?? .zero, size: pictured), display: true) }
        // It may not have been drawn yet.
        try await pause(1.2)
    }

    /// Saves the window as it is now, with a sheet over it if there is one.
    /// The first steps have a window as large as what is in it.
    private static func shot(_ name: String, resizes: Bool = true) async throws {
        for _ in 0..<4 {
            try await toFront(resizes: resizes)
            if NSApp.isActive { break }
        }
        guard let w = window, let whole = image(of: w, shadow: true), let bare = image(of: w, shadow: false) else { throw Failure("no picture for \(name)") }
        var result = whole
        if let sheet = w.attachedSheet, let over = image(of: sheet, shadow: false) {
            // The shadow is wider below than above: the window sits where its bare picture matches.
            let scale = CGFloat(bare.width) / w.frame.width
            let left = CGFloat(whole.width - bare.width) / 2, top = CGFloat(whole.height - bare.height) * 0.36
            let x = left + (sheet.frame.minX - w.frame.minX) * scale, y = top + (w.frame.maxY - sheet.frame.maxY) * scale
            let c = CGContext(data: nil, width: whole.width, height: whole.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(whole, in: CGRect(x: 0, y: 0, width: whole.width, height: whole.height))
            c.draw(over, in: CGRect(x: x, y: CGFloat(whole.height) - y - CGFloat(over.height), width: CGFloat(over.width), height: CGFloat(over.height)))
            result = c.makeImage() ?? whole
        }
        guard let png = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]) else { throw Failure("no file for \(name)") }
        try png.write(to: out.appending(path: "\(name).png"))
        print("SHOTS \(name) \(result.width)x\(result.height)\(NSApp.isActive ? "" : " NOT IN FRONT")")
    }

    private struct Failure: Error, CustomStringConvertible { let description: String; init(_ s: String) { description = s } }

    private static func pause(_ seconds: Double) async throws { try await Task.sleep(for: .milliseconds(Int(seconds * 1000))) }

    private static func until(_ seconds: Double, _ what: String, _ f: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !f() {
            if Date() > end { throw Failure("waited too long for \(what)") }
            try await pause(0.2)
        }
    }
}
#endif
