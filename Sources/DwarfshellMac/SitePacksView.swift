import DS4Link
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
    /// The sites of the project, which the packs change.
    let kept: SitesWork
    @State private var work = SitePacksWork()
    private var web: ProjectWeb { ProjectWeb(places: model.places, project: project) }
    private var rules: WebRules? { kept.rules }
    private var working: SitePack? { work.working }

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
                if let n = work.notes[p] { Label(n, jelly: .warning).font(.callout).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            if working == p { ProgressView().controlSize(.small) }
            else if missing.isEmpty { Button("Remove") { work.remove(p, from: kept, web) }.disabled(working != nil) }
            else {
                Button { work.add(p, to: kept, web) } label: {
                    if missing.count == p.hosts.count { Text("Add") } else { Text("Add the missing \(missing.count)") }
                }
                .disabled(working != nil || rules == nil)
            }
        }
        .padding(.vertical, 12)
    }
}
