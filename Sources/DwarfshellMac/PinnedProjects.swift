import DwarfshellCore
import SwiftUI

/// A project that follows the pointer, between the pinned ones and the others.
/// The lists change only where it is dropped: a view that goes away would end the drag.
@MainActor @Observable final class ProjectDrag {
    static let space = "sidebar"

    private(set) var project: String?
    private(set) var wasPinned = false
    /// Where it would be dropped among the pinned ones. Nil outside.
    private(set) var slot: Int?
    /// Changes at every step of the pointer: only the copy reads it.
    private(set) var at = CGPoint.zero
    @ObservationIgnored private var start = CGPoint.zero
    @ObservationIgnored private var isLanding = false
    /// The pinned projects, in the space of the sidebar.
    @ObservationIgnored var area = CGRect.zero
    /// The title of the others while they are closed, and how to open them.
    @ObservationIgnored var closed: (title: CGRect, open: () -> Void)?
    @ObservationIgnored private var opening: Task<Void, Never>?

    var layout: PinnedLayout { PinnedLayout(width: area.width) }

    func follow(_ p: String, _ g: DragGesture.Value, _ model: AppModel, still: Bool) {
        if project != p || isLanding { project = p; wasPinned = model.pinned.contains(p); slot = nil; isLanding = false; start = g.startLocation }
        at = g.location
        if isOverClosed {
            // Not for one that only passes by.
            if opening == nil {
                opening = Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    if !Task.isCancelled, isOverClosed { closed?.open() }
                }
            }
        } else { opening?.cancel(); opening = nil }
        // Some room around, so that a shaky hand does not remove what it only wants to move.
        var now: Int?
        if area.insetBy(dx: -24, dy: -20).contains(at) {
            now = layout.slot(at: CGPoint(x: at.x - area.minX, y: at.y - area.minY), count: model.pinned.count + (wasPinned ? 0 : 1))
        }
        guard now != slot else { return }
        withAnimation(still ? nil : .snappy(duration: 0.22)) {
            slot = now
            if wasPinned, let now { model.pin(p, at: now) }
        }
    }

    func drop(_ p: String, _ model: AppModel, still: Bool) {
        guard project == p, !isLanding else { return }
        isLanding = true
        if wasPinned, slot == nil, isOverClosed { closed?.open() }
        let end: CGPoint? = if let slot { CGPoint(x: area.minX + layout.center(slot).x, y: area.minY + layout.center(slot).y) } else { wasPinned ? nil : start }
        withAnimation(still ? nil : .snappy(duration: 0.2)) {
            if let slot { model.pin(p, droppedAt: slot) } else if wasPinned { model.pin(p, false) }
        }
        guard let end, !still else { clear(); return }
        withAnimation(.snappy(duration: 0.18)) { at = end } completion: { if self.isLanding { self.clear() } }
    }

    /// Its view has gone, for example because the project was deleted.
    func lost(_ p: String) { if project == p, !isLanding { clear() } }

    private var isOverClosed: Bool { closed?.title.insetBy(dx: 0, dy: -6).contains(at) == true }
    private func clear() { project = nil; slot = nil; isLanding = false; opening?.cancel(); opening = nil }
}

extension View {
    func draggable(_ project: String, _ drag: ProjectDrag) -> some View { modifier(Dragging(project: project, drag: drag)) }
}

private struct Dragging: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let project: String
    let drag: ProjectDrag

    func body(content: Content) -> some View {
        content.highPriorityGesture(DragGesture(minimumDistance: 5, coordinateSpace: .named(ProjectDrag.space))
            .onChanged { drag.follow(project, $0, model, still: still) }
            .onEnded { _ in drag.drop(project, model, still: still) })
    }
}

/// Looks like what it would become there: a tile among the pinned ones, a row outside.
struct DraggedProject: View {
    @Environment(AppModel.self) private var model
    let drag: ProjectDrag

    var body: some View {
        if let p = drag.project {
            Group {
                if drag.slot != nil { ProjectTile(project: p).frame(width: drag.layout.tile) }
                else {
                    HStack(spacing: 8) {
                        ProjectIcon(project: p, size: 15, muted: true).frame(width: 20)
                        Text(verbatim: model.title(p)).fontWeight(.medium).lineLimit(1)
                    }
                    .padding(.horizontal, 10).frame(height: 34).frame(maxWidth: 200).fixedSize()
                }
            }
            .background(.regularMaterial, in: .rect(cornerRadius: 11))
            .shadow(color: .black.opacity(0.25), radius: 6, y: 3).scaleEffect(1.06)
            .position(drag.at).allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// The pinned projects, which can be dragged into another order or away, and the
/// button for a new one.
struct PinnedProjects: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let drag: ProjectDrag
    @State private var naming = false
    @State private var isOver = false
    @State private var showsNew = false

    /// With an empty place for one that comes from the others.
    private var shown: [String] {
        var all = model.pinned
        if let p = drag.project, !drag.wasPinned, let i = drag.slot { all.place(p, at: i) }
        return all
    }

    var body: some View {
        let shown = shown
        // With full rows it would need one only for itself: it comes when the pointer is here.
        let hasRoom = !shown.count.isMultiple(of: PinnedLayout.columns) || shown.isEmpty
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PinnedLayout.gap), count: PinnedLayout.columns), spacing: PinnedLayout.gap) {
            ForEach(shown, id: \.self) { p in
                ProjectTile(project: p)
                    // Its place stays empty while a copy follows the pointer.
                    .opacity(drag.project == p ? 0 : 1)
                    .draggable(p, drag)
                    .onDisappear { if drag.wasPinned { drag.lost(p) } }
                    .accessibilityAction(named: "Move Back") { model.pin(p, at: (model.pinned.firstIndex(of: p) ?? 0) - 1) }
                    .accessibilityAction(named: "Move Forward") { model.pin(p, at: (model.pinned.firstIndex(of: p) ?? 0) + 1) }
            }
            if hasRoom || showsNew { NewProjectTile { naming = true }.transition(.opacity) }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(ProjectDrag.space)) } action: { drag.area = $0 }
        .contentShape(.rect)
        .onHover { isOver = $0 }
        // Not for a pointer that only passes by, and with time to reach the new row.
        .task(id: isOver) {
            try? await Task.sleep(for: .milliseconds(isOver ? 150 : 300))
            guard !Task.isCancelled, showsNew != isOver else { return }
            withAnimation(still ? nil : .snappy(duration: 0.2)) { showsNew = isOver }
        }
        .sheet(isPresented: $naming) { NewProjectSheet(opens: true) }
    }
}

private struct NewProjectTile: View {
    let action: () -> Void
    @State private var plays = 0
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            MovingIcon(jelly: .plus, plain: !hovering, size: 15, plays: plays).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: PinnedLayout.height)
                .background(.primary.opacity(hovering ? 0.05 : 0), in: .rect(cornerRadius: 11))
                .overlay { RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.jelly)
        .onHover { hovering = $0; if $0 { plays += 1 } }
        .help("New project").accessibilityLabel("New project")
    }
}
