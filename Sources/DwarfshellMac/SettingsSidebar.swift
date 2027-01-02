import DS4Link
import DwarfshellCore
import SwiftUI

/// The pages in the order of the sidebar.
enum SettingsGroup: CaseIterable {
    case general, agent, support

    var title: LocalizedStringResource {
        switch self {
        case .general: "General"
        case .agent: "Agent"
        case .support: "Support"
        }
    }
    var pages: [SettingsPage] {
        switch self {
        case .general: [.look, .notifications, .phone]
        case .agent: [.model, .work, .space]
        case .support: [.health, .info]
        }
    }
}

enum SettingsPage: CaseIterable {
    case look, notifications, phone, model, work, space, health, info

    var title: LocalizedStringResource {
        switch self {
        case .look: "Appearance and language"
        case .notifications: "Notifications"
        case .phone: "iPhone"
        case .model: "AI model"
        case .work: "Chats and projects"
        case .space: "Memory and disk"
        case .health: "App status"
        case .info: "Info"
        }
    }
    var jelly: Jelly {
        switch self {
        case .look: .palette
        case .notifications: .alarm
        case .phone: .smartphone
        case .model: .brain
        case .work: .sprout
        case .space: .package
        case .health: .heartPulse
        case .info: .knowledge
        }
    }
}

/// Takes the place of the chats while the settings are open.
struct SettingsSidebar: View {
    @Environment(AppModel.self) private var model
    /// The same choice as with the chats: going from one to the other changes only what the sidebar lists.
    @AppStorage("showsSidebar") private var showsSidebar = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SidebarBar(stays: $showsSidebar)
            SidebarRow(isSelected: false) { model.closeSettings() } label: { _, _ in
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
            Text("Settings").font(.headline).padding(.horizontal, 8).padding(.top, 14)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(SettingsGroup.allCases, id: \.self) { g in
                        SidebarTitle(g.title)
                        ForEach(g.pages, id: \.self) { row($0) }
                    }
                }
                .padding(.bottom, 10)
            }
            .scrollIndicators(.never)
        }
        .padding(.leading, 10)
        .task { await model.checkHealth() }
    }

    private func row(_ p: SettingsPage) -> some View {
        let isSelected = model.settingsPage == p
        return SidebarRow(isSelected: isSelected) { model.openSettings(p) } label: { plays, isOver in
            MovingIcon(jelly: p.jelly, plain: !isSelected && !isOver, plays: plays).foregroundStyle(.secondary).frame(width: 20)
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
