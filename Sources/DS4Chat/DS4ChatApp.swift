import DS4ChatCore
import SwiftUI

@main
struct DS4ChatApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("DS4 Chat", id: "main") {
            ContentView()
                .environment(delegate.model)
                .environment(\.locale, Locale(identifier: "it_IT"))
                .frame(minWidth: 640, minHeight: 420)
        }
        .defaultSize(width: 980, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Nuova chat") { delegate.model.newChat() }.keyboardShortcut("n")
            }
            CommandMenu("Progetti") {
                Button("Tutte le chat") { delegate.model.openProject = nil }.keyboardShortcut("0")
                Divider()
                ForEach(Array(delegate.model.favorites.prefix(9).enumerated()), id: \.element) { i, p in
                    Button(p) { delegate.model.open(p) }.keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                }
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
