import DwarfshellCore
import SwiftUI

extension SitePack {
    var title: LocalizedStringResource {
        switch self {
        case .programming: "Programming"
        case .encyclopedias: "Encyclopedias"
        case .travel: "Travel"
        case .research: "Scientific research"
        case .data: "Public data"
        case .design: "Design"
        }
    }
    var jelly: Jelly {
        switch self {
        case .programming: .code
        case .encyclopedias: .knowledge
        case .travel: .plane
        case .research: .test
        case .data: .lineChart
        case .design: .palette
        }
    }
}

/// Sites to add by theme. Every name is in sight before the click.
struct SitePacksView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let project: String
    @Binding var rules: WebRules?
    @State private var working: SitePack?
    @State private var notes: [SitePack: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Site packs").font(.title2.bold())
            Text("They are added to this project only to read, subsites included. They are useful sites, not guaranteed ones: even a read can carry some data out.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(SitePack.allCases) { p in
                        if p != SitePack.allCases.first { Divider() }
                        row(p)
                    }
                }
                .padding(.trailing, 14)
            }
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 560, height: 560)
    }

    private func row(_ p: SitePack) -> some View {
        let sites = rules?.sites ?? [], missing = p.missing(from: sites)
        return HStack(alignment: .top, spacing: 12) {
            Image(jelly: p.jelly, size: 22).frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text(p.title).fontWeight(.medium)
                Text(verbatim: p.hosts.joined(separator: ", ")).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                if let n = notes[p] { Label(n, jelly: .warning).font(.callout).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            if working == p { ProgressView().controlSize(.small) }
            else if missing.isEmpty { Button("Remove") { work(p) { (try await model.workshop.remove(p, in: project), []) } }.disabled(working != nil) }
            else {
                Button { work(p) { try await model.workshop.add(p, in: project) } } label: {
                    if missing.count == p.hosts.count { Text("Add") } else { Text("Add the missing \(missing.count)") }
                }
                .disabled(working != nil || rules == nil)
            }
        }
        .padding(.vertical, 12)
    }

    private func work(_ p: SitePack, _ job: @escaping @MainActor () async throws -> (WebRules, [String])) {
        working = p; notes[p] = nil
        Task {
            do {
                let (r, refused) = try await job()
                rules = r
                if !refused.isEmpty { notes[p] = String(localized: "Not added, because they are blocked: \(refused.joined(separator: ", "))") }
            } catch {
                notes[p] = error.localizedDescription
                if let r = try? await model.workshop.web(in: project) { rules = r }
            }
            working = nil
        }
    }
}
