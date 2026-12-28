import DS4ChatCore
import SwiftUI

@main
struct DS4ChatApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("DS4 Chat", id: "main") {
            ContentView()
                .environment(delegate.model)
                .frame(minWidth: 640, minHeight: 420)
        }
        .defaultSize(width: 980, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nuova chat") { delegate.model.newChat() }.keyboardShortcut("n")
            }
            CommandMenu("Modello") {
                Button("Interrompi la risposta") { delegate.model.engine.stop() }
                    .keyboardShortcut(".")
                Divider()
                Button("Riavvia il modello") { delegate.model.restart() }
                Button("Scarica dalla memoria") { delegate.model.unload() }
            }
        }
        Settings { SettingsView().environment(delegate.model) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_: Notification) { model.start() }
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
