import DwarfshellCore
import SwiftUI

/// The pinned projects, which can be dragged into another order, and the
/// button for a new one.
struct PinnedProjects: View {
    private struct Drag { let project: String; var at: CGPoint; let grip: CGSize }
    private static let space = "pinned"

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var width = 0.0
    @State private var drag: Drag?
    @State private var naming = false

    var body: some View {
        let layout = PinnedLayout(width: width), pinned = model.pinned
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PinnedLayout.gap), count: PinnedLayout.columns), spacing: PinnedLayout.gap) {
            ForEach(pinned, id: \.self) { p in
                ProjectTile(project: p)
                    // Its place stays empty while a copy follows the pointer.
                    .opacity(drag?.project == p ? 0 : 1)
                    .highPriorityGesture(dragging(p, layout))
                    .accessibilityAction(named: "Move Back") { model.pin(p, at: (pinned.firstIndex(of: p) ?? 0) - 1) }
                    .accessibilityAction(named: "Move Forward") { model.pin(p, at: (pinned.firstIndex(of: p) ?? 0) + 1) }
            }
            NewProjectTile { naming = true }
        }
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .overlay(alignment: .topLeading) {
            if let drag {
                ProjectTile(project: drag.project).frame(width: layout.tile)
                    .background(.regularMaterial, in: .rect(cornerRadius: 11))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3).scaleEffect(1.06)
                    .position(drag.at).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        .coordinateSpace(.named(Self.space))
        .sheet(isPresented: $naming) { NewProjectSheet(opens: true) }
    }

    private func dragging(_ p: String, _ layout: PinnedLayout) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named(Self.space))
            .onChanged { g in
                guard let now = model.pinned.firstIndex(of: p) else { drag = nil; return }
                if drag?.project != p {
                    let c = layout.center(now)
                    drag = Drag(project: p, at: c, grip: CGSize(width: c.x - g.startLocation.x, height: c.y - g.startLocation.y))
                }
                guard let grip = drag?.grip else { return }
                let at = CGPoint(x: g.location.x + grip.width, y: g.location.y + grip.height)
                drag?.at = at
                let slot = layout.slot(at: at, count: model.pinned.count)
                if slot != now { withAnimation(still ? nil : .snappy(duration: 0.22)) { model.pin(p, at: slot) } }
            }
            .onEnded { _ in
                guard drag?.project == p, let i = model.pinned.firstIndex(of: p), !still else { drag = nil; return }
                withAnimation(.snappy(duration: 0.18)) { drag?.at = layout.center(i) } completion: { drag = nil }
            }
    }
}

private struct NewProjectTile: View {
    let action: () -> Void
    @State private var plays = 0
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            MovingIcon(jelly: .plus, plain: true, size: 15, plays: plays).foregroundStyle(.secondary)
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
