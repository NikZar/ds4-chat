import DwarfshellCore
import SwiftUI

@main
struct DwarfshellApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage("showsSidebar") private var showsSidebar = true

    var body: some Scene {
        Window("Dwarfshell", id: "main") {
            ContentView()
                .environment(delegate.model)
                .containerBackground(.regularMaterial, for: .window)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 720)
        .commands {
            CommandGroup(replacing: .appInfo) { Button("About Dwarfshell") { About.show() } }
            CommandGroup(replacing: .appSettings) { SettingsButton(model: delegate.model) }
            CommandGroup(replacing: .newItem) {
                Button("New chat") { delegate.model.newChat() }.keyboardShortcut("n")
            }
            CommandGroup(replacing: .sidebar) {
                Button(showsSidebar ? "Hide Sidebar" : "Show Sidebar") { showsSidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                    // The settings need it.
                    .disabled(delegate.model.settingsPage != nil)
                Divider()
                Button("Previous Chat") { delegate.model.step(-1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button("Next Chat") { delegate.model.step(1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
                Divider()
            }
            CommandMenu("Projects") {
                Button("All chats") { delegate.model.showAllChats() }.keyboardShortcut("0")
                Divider()
                ForEach(Array(delegate.model.pinned.prefix(9).enumerated()), id: \.element) { i, p in
                    Button { delegate.model.open(p) } label: { Text(verbatim: delegate.model.title(p)) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }
            CommandGroup(replacing: .help) { WelcomeButton(model: delegate.model); StatusButton(model: delegate.model); IconGuideButton() }
            CommandMenu("Model") {
                Button("Stop the Reply") { delegate.model.engine.stop() }
                    .keyboardShortcut(".")
                Divider()
                Button("Restart the Model") { delegate.model.restart() }
                Button("Unload from Memory") { delegate.model.unload() }
            }
        }
        WindowGroup("The agent's browser", id: BrowserWindow.id, for: String.self) { $project in
            if let project { BrowserWindow(project: project).environment(delegate.model) }
        }
        .defaultSize(width: 900, height: 720)
        .defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
        WindowGroup("A section of a project", id: SectionWindow.id, for: SectionWindow.Place.self) { $place in
            if let place { SectionWindow(place: place).environment(delegate.model) }
        }
        .defaultSize(width: 900, height: 720)
        .defaultLaunchBehavior(.suppressed).restorationBehavior(.disabled)
        Window("The Dwarfshell Icon", id: IconGuide.window) {
            IconGuide()
        }
        .defaultSize(width: 720, height: 760)
        .windowResizability(.contentMinSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    #if SHOTS
    // The pictures of the documentation are made with data of their own: see Shots.swift.
    let model = AppModel(support: Shots.work.appending(path: "data"), caches: Shots.work.appending(path: "caches"))
    #else
    let model = AppModel()
    #endif
    private var dock: DockIcon?
    private var notifier: Notifier?
    private var phoneNotifier: PhoneNotices?
    private var events: Any?

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.appearance = model.appearance.native
        dock = DockIcon(model)
        notifier = Notifier(model)
        phoneNotifier = PhoneNotices(model)
        model.launch()
        model.applyRemote()
        Task { await model.watchIdle() }
        #if SHOTS
        Task { await Shots.run(model) }
        #endif
        events = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .scrollWheel, .mouseMoved]) { [model] e in
            if NSApp.isActive { model.used() }
            return e
        }
    }

    func applicationDidBecomeActive(_: Notification) { model.markSeen(); model.used(); notifier?.clear() }
    /// A phone needs the app also without its window: the Dock icon brings it back.
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { !model.allowsPhones && !model.downloader.isBusy }

    /// Let the server save its cache and free the memory before we go.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        Task {
            model.remote.stop()
            await model.downloader.stop()
            await model.engine.shutdown()
            await Task.detached { [light = model.light] in light.endEverything() }.value
            dock?.leave()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
