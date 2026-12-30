import DS4Link
import DwarfshellCore
import SwiftUI

/// What each way of working does, and what it cannot protect from.
struct AutonomyGuide: View {
    @Environment(\.dismiss) private var dismiss
    /// Commands of one request before the app asks anyway.
    let limit: Int
    var isLight = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How the agent works").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 10) {
                        GridRow {
                            Color.clear.frame(width: 100, height: 1)
                            Label("Works on its own", jelly: .agent)
                            Label("Asks every time", jelly: .approval)
                        }
                        .fontWeight(.semibold)
                        row("Commands and files", "It runs commands and creates, changes or deletes the project's files without asking.", "Every command waits for your yes. You see its exact text first.")
                        row("When it stops", "When it cannot copy the files first, and every \(limit) commands of the same request.", "At every command.")
                        row("Limits", "You may notice a mistake only after it is made.", "It is slower, and the commands are technical: a yes given without reading protects little.")
                        row("Good for", "Everyday work.", "Delicate projects, or to see how it works.")
                    }
                    if isLight { lightFacts } else { isolatedFacts }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 14)
            }
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 720, height: 640)
    }

    private let doors: LocalizedStringResource = "The services you connect always ask before an action, also when the agent works on its own, until you unlock that action. What the agent reads there may have been written by others, and could end up in the sites you have allowed."

    private var lightFacts: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("In a light project").font(.headline)
            fact(.folder, "On the Mac, in one folder", "Commands run on your Mac and work on your real files. macOS does not let them write outside the project's folder, nor read your other files, your keys or your screen.")
            fact(.shieldAlert, "A thinner wall", "A virtual machine is another computer: here only the rules of macOS hold the agent. For code you do not trust, use an isolated project.")
            fact(.globe, "One site at a time", "Every new site waits for your yes, which covers reading and sending: the app does not look inside the connection. Your local network is never reached. The list of dangerous sites does not apply here.")
            fact(.warning, "What you open yourself", "A file changed by the agent is outside the fence once you open or run it yourself. Look at the changes before you do.")
            fact(.terminal, "Running programs", "A program that stays on, like the preview of a site, is in the same fence. Only this Mac can reach it, not your network. It is in the project's “Programs”, where you can stop it.")
            fact(.puzzle, "Doors", doors)
            fact(.repository, "Git", "The agent can commit in a repository that is already there. It cannot create one, or change its settings and hooks, because your own Git would run them.")
            fact(.history, "Going back", "Before each request that uses commands, the app copies the folder. What the agent has sent to a site cannot be taken back.")
        }
    }

    @ViewBuilder private var isolatedFacts: some View {
        Text("On the web").font(.headline)
        Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 10) {
            GridRow {
                Color.clear.frame(width: 100, height: 1)
                ForEach(WebMode.allCases, id: \.self) { Label($0.title, jelly: $0.jelly).fixedSize(horizontal: false, vertical: true) }
            }
            .fontWeight(.semibold)
            row("Reading", "The sites you allow. It asks for the others.", "Every public site.", "Every public site.")
            row("Sending data", "Asks you, unless you have allowed that site.", "Asks you, unless you have allowed that site.", "Never asks.")
            row("Limits", "A site you allow can receive data even from a simple read, in the address: allow only sites you trust.", "Each read carries at most 4 KB, but many reads together can carry data out, to any site.", "Nothing is held back. A page with hidden instructions could make the agent send out the project's files.")
            row("Good for", "Everyday work.", "Research, in projects without secrets.", "Trials, in projects without private data.")
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Always true").font(.headline)
            fact(.package, "Isolated from the Mac", "It works in the project's environment. It never touches the Mac's files, and sees only the copies you give it.")
            fact(.globe, "Never the local network", "It reaches only public sites, never the Mac or the devices at home. Every access is in the activity panel, and your keys go only to their own sites.")
            fact(.terminal, "Running programs", "A program that stays on between one request and the next runs in the same environment, without your keys. It is in the project's “Programs”, where you can stop it.")
            fact(.puzzle, "Doors", doors)
            fact(.block, "Blocked sites", "Sites on a public list of scams and malware, and those you block, are never reached, whatever you choose. The list stops known dangers, not data sent to an ordinary site.")
            fact(.history, "Going back", "Before each request that uses commands, the app copies the project's files. The copy does not include programs installed in the system.")
        }
    }

    @ViewBuilder private func row(_ title: LocalizedStringResource, _ cells: LocalizedStringResource...) -> some View {
        Divider()
        GridRow {
            Text(title).fontWeight(.medium).frame(width: 100, alignment: .leading)
            ForEach(cells.indices, id: \.self) { cell(cells[$0]) }
        }
    }

    private func cell(_ t: LocalizedStringResource) -> some View {
        Text(t).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fact(_ jelly: Jelly, _ title: LocalizedStringResource, _ text: LocalizedStringResource) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(jelly: jelly, size: 18).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) { Text(title).fontWeight(.medium); cell(text) }
        }
        .accessibilityElement(children: .combine)
    }
}
