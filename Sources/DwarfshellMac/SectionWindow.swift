import DwarfshellCore
import SwiftUI

/// A section of a project in a window of its own, as large as the user likes: what a program writes and the changes of a
/// repository are wide, and the panel is not. It shows the same thing as the panel, which keeps it too.
struct SectionWindow: View {
    static let id = "project-section"
    /// Which section, of which project.
    struct Place: Codable, Hashable {
        var project: String
        var section: String
        init(_ section: ProjectSection, of project: String) { self.project = project; self.section = section.rawValue }
    }
    /// The sections whose content is wider than the panel. The browser of the agent has a window of its own kind.
    static func has(_ s: ProjectSection) -> Bool { [.programs, .repository].contains(s) }

    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    let place: Place

    var body: some View {
        let section = ProjectSection(rawValue: place.section)
        Group {
            switch section {
            case .programs: SessionsView(project: place.project)
            case .repository: RepositoryView(project: place.project)
            default: EmptyView()
            }
        }
        .padding(16).frame(minWidth: 520, maxWidth: .infinity, minHeight: 400, maxHeight: .infinity, alignment: .topLeading).tint(.iconModel)
        .navigationTitle(Text(verbatim: "\(section.map { String(localized: $0.title) } ?? ""): \(model.title(place.project))"))
        .onChange(of: model.projects.contains(place.project), initial: true) { _, isThere in if !isThere { dismissWindow(id: Self.id, value: place) } }
    }
}

/// In the panel, beside the name of a section that has a window.
struct SectionWindowButton: View {
    @Environment(\.openWindow) private var openWindow
    let section: ProjectSection
    let project: String

    var body: some View {
        Button("Open in a window") { openWindow(id: SectionWindow.id, value: SectionWindow.Place(section, of: project)) }
            .buttonStyle(.link).font(.callout)
            .help("The same thing, as large as you like. The panel keeps it too.")
            #if SHOTS
            .onChange(of: Pictured.shared.opens) { _, opens in if opens { openWindow(id: SectionWindow.id, value: SectionWindow.Place(section, of: project)) } }
            #endif
    }
}
