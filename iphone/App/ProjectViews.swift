import DS4Link
import LocalAuthentication
import SwiftUI

/// The pinned projects, in the order they have on the Mac.
struct PinnedGrid: View {
    let projects: [MacState.Project]
    let open: (String) -> Void
    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 10)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            ForEach(projects) { p in
                Button { open(p.id) } label: {
                    HStack(spacing: 10) {
                        ProjectMark(project: p, size: 26)
                        Text(verbatim: p.title).fontWeight(.medium).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        ProjectActivity(project: p.id)
                    }
                    .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 58)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 16))
                    .contentShape(.rect(cornerRadius: 16))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct ProjectRow: View {
    let project: MacState.Project

    var body: some View {
        HStack(spacing: 12) {
            ProjectMark(project: project)
            Text(verbatim: project.title).lineLimit(1)
            Spacer(minLength: 0)
            ProjectActivity(project: project.id)
        }
    }
}

/// One of its chats needs the user, or is at work.
private struct ProjectActivity: View {
    @Environment(MacClient.self) private var mac
    let project: String

    var body: some View {
        if mac.state.question?.project == project { Image(jelly: .circleAlert, size: 18).accessibilityLabel("Waiting for your answer") }
        else if let a = mac.state.active, mac.state.chats.first(where: { $0.id == a })?.project == project { ProgressView() }
    }
}

struct ProjectView: View {
    @Environment(MacClient.self) private var mac
    let project: String
    @State private var showsSettings = false

    var body: some View {
        let p = mac.state.projects.first { $0.id == project }, chats = mac.state.chats.filter { $0.project == project }
        List {
            ForEach(chats) { c in NavigationLink(value: Place.chat(c.id)) { ChatRow(chat: c, project: nil) } }
        }
        .overlay { if chats.isEmpty { ContentUnavailableView { Label { Text("No chats yet") } icon: { Image(jelly: .thread, size: 44) } } } }
        .navigationTitle(Text(verbatim: p?.title ?? project))
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Project settings", systemImage: "slider.horizontal.3") { showsSettings = true }.disabled(mac.state.newReasoning == nil).tint(.primary)
                NavigationLink(value: Place.new(project: project)) { Label("New chat", systemImage: "square.and.pencil") }.disabled(mac.status != .connected).tint(.primary)
            }
        }
        .sheet(isPresented: $showsSettings) { ChatSettingsView(chat: nil, project: project, reasoning: nil) }
    }
}

/// The settings of one chat and of its project. What touches safety is changed
/// by the Mac, after Face ID.
struct ChatSettingsView: View {
    @Environment(MacClient.self) private var mac
    @Environment(\.dismiss) private var dismiss
    let chat: UUID?
    let project: String?
    /// Only for a chat that has not started.
    let reasoning: Binding<Reasoning>?

    var body: some View {
        NavigationStack {
            Form {
                if let reasoning {
                    Section {
                        Picker("Reasoning", selection: reasoning) { ForEach(Reasoning.allCases, id: \.self) { Text($0.label).tag($0) } }
                    } footer: { Text("How much it reasons before answering. It stays the same for the whole chat.") }
                } else if let r = mac.state.chats.first(where: { $0.id == chat })?.reasoning {
                    Section { LabeledContent("Reasoning") { Text(r.label) } } footer: { Text("How much it reasons. Choose it before the first message.") }
                }
                if let project { ProjectSections(project: project) }
            }
            .navigationTitle(project.map { p in Text(verbatim: mac.state.projects.first { $0.id == p }?.title ?? p) } ?? Text("Chat")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

extension Reasoning {
    var label: LocalizedStringResource {
        switch self {
        case .low: "Quick"
        case .high: "Thorough"
        case .max: "Maximum"
        }
    }
}

private struct ProjectSections: View {
    @Environment(MacClient.self) private var mac
    let project: String
    /// What is waiting for Face ID or for the Mac.
    @State private var changing: ProjectChange?
    @State private var problem: LocalizedStringResource?
    @State private var newSite = ""

    var body: some View {
        let page = mac.page.flatMap { $0.project == project ? $0 : nil }
        Group {
            if let problem { Section { Label { Text(problem) } icon: { Image(jelly: .warning) } } }
            if let page {
                Section {
                    row("Works on its own", "Runs commands and changes the project's files without asking. For the web, the choice below holds.", .agent,
                        isChosen: !page.asksEverything, .asksEverything(false), page)
                    row("Asks every time", "Waits for your yes before every command, even just to read a file.", .approval,
                        isChosen: page.asksEverything, .asksEverything(true), page)
                } header: { Text("Confirmations") } footer: { Text("Every change asks for Face ID or the passcode.") }
                if let web = page.web {
                    Section("Web") {
                        row("Only chosen sites", "Reads the sites you allow. Asks you for every new site and before sending data.", .guardrails, isChosen: web == .chosen, .web(.chosen), page)
                        row("Reads the whole web", "Reads any public site without asking. Still asks before sending data, and stops reads with too long an address.", .globe,
                            isChosen: web == .read, .web(.read), page)
                        if web == .open {
                            ChoiceRow(title: "Open web, not safe", detail: "Reads any public site and sends data to it without asking. It can be chosen only on the Mac.", jelly: .warning, isChosen: true)
                        }
                    }
                    sites(page)
                } else {
                    Section { Label { Text("The project's environment is off. Prepare it on the Mac to change the web and the sites.") } icon: { Image(jelly: .package) } }
                }
            } else {
                Section {
                    if mac.status == .connected { HStack(spacing: 10) { ProgressView(); Text("Asking the Mac…") } } else { Text("Not connected to the Mac") }
                }
            }
        }
        .disabled(changing != nil)
        .task(id: mac.status == .connected) { if mac.status == .connected { mac.showSettings(of: project) } }
    }

    private func row(_ title: LocalizedStringResource, _ detail: LocalizedStringResource, _ jelly: Jelly, isChosen: Bool, _ c: ProjectChange, _ page: ProjectPage) -> some View {
        Button { if !isChosen { change(c, page) } } label: { ChoiceRow(title: title, detail: detail, jelly: jelly, isChosen: isChosen, isWaiting: changing == c) }
            .buttonStyle(.plain)
    }

    private func sites(_ page: ProjectPage) -> some View {
        Section {
            ForEach(page.sites) { s in
                HStack {
                    Text(verbatim: s.host).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    if changing == .remove(s.host) { ProgressView() }
                    Text(s.sends ? "Read and send" : "Read only").font(.footnote).foregroundStyle(.secondary)
                }
                .swipeActions { Button("Remove") { change(.remove(s.host), page) }.tint(.red) }
                .contextMenu { Button("Remove", role: .destructive) { change(.remove(s.host), page) } }
            }
            HStack {
                TextField(text: $newSite) { Text(verbatim: "example.com") }
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if case .allow = changing { ProgressView() }
                Button("Allow") {
                    if let h = SiteName.from(newSite) { change(.allow(h), page) } else { problem = "Write a name like example.com" }
                }
                .disabled(newSite.isEmpty)
            }
        } header: { Text("Allowed in this project") } footer: {
            Text("From here a site can only be read. To let it receive data, use the Mac. Swipe a site to remove it.")
        }
    }

    private func change(_ c: ProjectChange, _ page: ProjectPage) {
        changing = c; problem = nil
        Task {
            defer { changing = nil }
            do {
                switch try await mac.change(c, on: page) {
                case nil: if case .allow = c { newSite = "" }
                case .refused: problem = "The Mac did not accept the change. Try again."
                case .blocked: problem = "You have blocked this site. Unblock it on the Mac first."
                case .dangerous: problem = "This site is on the list of dangerous sites. If you know it, allow it on the Mac."
                case .unavailable: problem = "The project's environment does not answer. The change is not confirmed."
                }
            } catch { if !error.isCancelled { problem = "The Mac did not confirm. Check the values before trying again." } }
            if mac.page == nil { mac.showSettings(of: project) }
        }
    }
}

/// One way of working, with what it means.
private struct ChoiceRow: View {
    let title: LocalizedStringResource
    let detail: LocalizedStringResource
    let jelly: Jelly
    let isChosen: Bool
    var isWaiting = false

    var body: some View {
        HStack(spacing: 12) {
            Image(jelly: jelly, size: 26).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isWaiting { ProgressView() } else if isChosen { Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(.tint) }
        }
        .contentShape(.rect).accessibilityElement(children: .combine).accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension Error {
    /// The user closed Face ID.
    var isCancelled: Bool {
        [.userCancel, .appCancel, .systemCancel].contains((self as? LAError)?.code) || (self as NSError).code == errSecUserCanceled
    }
}
