import SwiftUI

/// What each way of working does, and what it cannot protect from.
struct AutonomyGuide: View {
    @Environment(\.dismiss) private var dismiss
    /// Commands of one request before the app asks anyway.
    let limit: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("How the agent works").font(.title2.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 10) {
                        GridRow {
                            Color.clear.frame(width: 120, height: 1)
                            Label("Works on its own", jelly: .agent)
                            Label("Asks every time", jelly: .approval)
                        }
                        .fontWeight(.semibold)
                        row("Commands and files", "It runs commands and creates, changes or deletes the project's files without asking.", "Every command waits for your yes. You see its exact text first.")
                        row("When it stops", "When it cannot copy the files first, and every \(limit) commands of the same request.", "At every command.")
                        row("Limits", "You may notice a mistake only after it is made.", "It is slower, and the commands are technical: a yes given without reading protects little.")
                        row("Good for", "Everyday work.", "Delicate projects, or to see how it works.")
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("The same in both").font(.headline)
                        fact(.package, "Isolated from the Mac", "It works in the project's environment. It never touches the Mac's files, and sees only the copies you give it.")
                        fact(.globe, "Sites", "It asks for new sites and before sending data, unless you have already allowed it. Even just reading a page can carry data out, in its address: allow only sites you trust.")
                        fact(.history, "Going back", "Before each request that uses commands, the app copies the project's files. The copy does not include programs installed in the system.")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 640, height: 580)
    }

    @ViewBuilder private func row(_ title: LocalizedStringResource, _ alone: LocalizedStringResource, _ asks: LocalizedStringResource) -> some View {
        Divider()
        GridRow {
            Text(title).fontWeight(.medium).frame(width: 120, alignment: .leading)
            cell(alone)
            cell(asks)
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
