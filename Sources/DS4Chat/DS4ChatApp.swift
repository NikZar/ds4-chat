import DS4ChatCore
import SwiftUI

@main
struct DS4ChatApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage("showsSidebar") private var showsSidebar = true

    var body: some Scene {
        Window("DS4 Chat", id: "main") {
            ContentView()
                .environment(delegate.model)
                .environment(\.locale, Locale(identifier: "it_IT"))
                .containerBackground(.regularMaterial, for: .window)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 980, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nuova chat") { delegate.model.newChat() }.keyboardShortcut("n")
            }
            CommandGroup(replacing: .sidebar) {
                Button(showsSidebar ? "Nascondi la barra laterale" : "Mostra la barra laterale") { showsSidebar.toggle() }
                    .keyboardShortcut("s", modifiers: [.command, .control])
                Divider()
                Button("Chat precedente") { delegate.model.step(-1) }.keyboardShortcut(.upArrow, modifiers: [.command, .option])
                Button("Chat successiva") { delegate.model.step(1) }.keyboardShortcut(.downArrow, modifiers: [.command, .option])
                Divider()
            }
            CommandMenu("Progetti") {
                Button("Tutte le chat") { delegate.model.openProject = nil }.keyboardShortcut("0")
                Divider()
                ForEach(Array(delegate.model.favorites.prefix(9).enumerated()), id: \.element) { i, p in
                    Button(p) { delegate.model.open(p) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
            }
            CommandGroup(replacing: .help) { IconGuideButton() }
            CommandMenu("Modello") {
                Button("Interrompi la risposta") { delegate.model.engine.stop() }
                    .keyboardShortcut(".")
                Divider()
                Button("Riavvia il modello") { delegate.model.restart() }
                Button("Scarica dalla memoria") { delegate.model.unload() }
            }
        }
        Window("L'icona di DS4 Chat", id: IconGuide.window) {
            IconGuide().environment(\.locale, Locale(identifier: "it_IT"))
        }
        .defaultSize(width: 720, height: 760)
        .windowResizability(.contentMinSize)
        Settings { SettingsView().environment(delegate.model).environment(\.locale, Locale(identifier: "it_IT")) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private var dock: DockIcon?

    func applicationDidFinishLaunching(_: Notification) {
        NSApp.appearance = model.appearance.native
        dock = DockIcon(model)
        model.start()
    }

    func applicationDidBecomeActive(_: Notification) { model.markSeen() }
    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

    /// Let the server save its cache and free the memory before we go.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await model.engine.shutdown()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
