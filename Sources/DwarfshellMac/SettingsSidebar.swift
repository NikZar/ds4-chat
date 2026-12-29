import DwarfshellCore
import SwiftUI

enum SettingsPage: CaseIterable {
    case look, notifications, model, isolation, space, phone, health, start

    var title: LocalizedStringResource {
        switch self {
        case .look: "Appearance and language"
        case .notifications: "Notifications"
        case .model: "Model"
        case .isolation: "Isolation"
        case .space: "Project space"
        case .phone: "iPhone"
        case .health: "Status"
        case .start: "New chats and projects"
        }
    }
    var jelly: Jelly {
        switch self {
        case .look: .palette
        case .notifications: .alarm
        case .model: .brain
        case .isolation: .guardrails
        case .space: .package
        case .phone: .smartphone
        case .health: .heartPulse
        case .start: .sprout
        }
    }
}

/// Takes the place of the chats while the settings are open.
struct SettingsSidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: WindowLayout.bar).titleArea()
            SidebarRow(isSelected: false) { model.closeSettings() } label: {
                Image(systemName: "chevron.left").font(.callout.weight(.semibold)).foregroundStyle(.secondary).frame(width: 20)
                Text("Back to the chats").lineLimit(1)
                Spacer(minLength: 0)
                // The chats are out of sight: what they need is not.
                if model.engine.waitsForUser {
                    Image(jelly: .circleAlert).help("Waiting for your answer").accessibilityLabel("Waiting for your answer")
                } else if !model.unread.isEmpty { UnreadDot() }
            }
            .keyboardShortcut(.cancelAction)
            .help("Back to the chats (Esc)")
            Text("Settings").font(.headline).padding(.horizontal, 8).padding(.top, 14).padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(SettingsPage.allCases.filter { $0 != .start }, id: \.self) { row($0) }
                    SidebarTitle("Starting values")
                    row(.start)
                }
                .padding(.bottom, 10)
            }
            .scrollIndicators(.never)
        }
        .padding(.leading, 10)
        .task { await model.checkHealth() }
    }

    private func row(_ p: SettingsPage) -> some View {
        SidebarRow(isSelected: model.settingsPage == p) { model.openSettings(p) } label: {
            Image(jelly: p.jelly).frame(width: 20)
            Text(p.title).lineLimit(1)
            Spacer(minLength: 0)
            if p == .health, model.faults > 0 { Image(jelly: .circleAlert).help("Something needs fixing").accessibilityLabel("Something needs fixing") }
        }
    }
}

/// In the menu of the app. The main window may be closed while another is open.
struct SettingsButton: View {
    @Environment(\.openWindow) private var openWindow
    let model: AppModel
    var body: some View {
        Button("Settings…") { openWindow(id: "main"); model.openSettings() }.keyboardShortcut(",")
    }
}

/// In the Help menu, where people look when something does not work.
struct StatusButton: View {
    @Environment(\.openWindow) private var openWindow
    let model: AppModel
    var body: some View { Button("Check the Status") { openWindow(id: "main"); model.openSettings(.health) } }
}
