import DwarfshellCore
import SwiftUI

/// The memory and the disk, drawn for who does not know how the app is made: the Mac, the model on it, and the closed
/// room of the projects with what fills it. Under the drawing, in common words, what the part under the pointer is.
struct SpaceDrawing: View {
    enum Piece: Hashable { case mac, model, room, memory, disk, programs }
    /// Nil before the first measure, and when there is no virtual machine yet.
    let space: Space?
    /// Nil without a model.
    let modelSize: LocalizedStringResource?
    let shown: Piece?
    let over: (Piece?) -> Void
    let openModel: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    /// A name wins over the drawing: it is in front.
    @State private var overName: Piece?
    @State private var overDrawing: Piece?
    /// In a narrow window the names keep their size: those on the right go against the edge, and no line ties them.
    @State private var isNarrow = false

    private static let size = CGSize(width: 500, height: 262)
    private typealias Box = (a: Spot, b: Spot)
    private static let mac: Box = ((0, 0, -6), (230, 170, 0)), model: Box = ((12, 66, 0), (62, 116, 34)), room: Box = ((88, 12, 0), (220, 158, 6))
    private static let memory: Box = ((146, 20, 6), (198, 64, 44)), disk: Box = ((102, 90, 6), (150, 146, 44)), programs: Box = ((172, 98, 6), (206, 136, 36))

    private var line: Color { .primary.opacity(0.3) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in
                let iso = Iso(k: g.size.width / Self.size.width, back: CGPoint(x: 225, y: 22)), regions = regions(iso)
                ZStack(alignment: .topLeading) {
                    Group {
                        scene(iso)
                        if let shown, let mark = regions.first(where: { $0.piece == shown })?.shape {
                            mark.stroke(isOfTheProjects(shown) ? Color.iconModel : .primary.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                        }
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                    // One layer above the drawing knows which part is under the pointer.
                    Color.clear.contentShape(.rect)
                        .onContinuousHover { phase in
                            var now: Piece?
                            if case .active(let p) = phase { now = regions.first { $0.shape.contains(p) }?.piece }
                            if now != overDrawing { overDrawing = now; tell() }
                        }
                        .onTapGesture { p in if regions.first(where: { $0.shape.contains(p) })?.piece == .model { openModel() } }
                        .pointerStyle(overDrawing == .model ? .link : nil)
                        .accessibilityHidden(true)
                    words(iso)
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                .animation(still ? nil : .easeInOut(duration: 0.3), value: space)
            }
            .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
            PartNote(note: note(of: shown ?? .room), height: isNarrow ? 60 : 46)
        }
        .onGeometryChange(for: Bool.self) { $0.size.width < 480 } action: { isNarrow = $0 }
        .frame(maxWidth: .infinity).padding(.vertical, 4)
        .accessibilityElement(children: .contain).accessibilityLabel(Text("Memory and disk"))
    }

    private func tell() { over(overName ?? overDrawing) }
    private func isOfTheProjects(_ p: Piece) -> Bool { [.room, .memory, .disk, .programs].contains(p) }

    /// From the front to the back: the first that holds the pointer is the one that is seen.
    private func regions(_ iso: Iso) -> [(piece: Piece, shape: Path)] {
        var all: [(Piece, Box)] = [(.memory, Self.memory), (.disk, Self.disk), (.model, Self.model), (.room, Self.room), (.mac, Self.mac)]
        if hasPrograms { all.insert((.programs, Self.programs), at: 0) }
        return all.map { ($0.0, iso.rim($0.1.a, $0.1.b)) }
    }

    /// Its size is known only while the virtual machine is on.
    private var hasPrograms: Bool { space?.size.programs != nil }

    // MARK: The parts

    @ViewBuilder private func scene(_ iso: Iso) -> some View {
        IsoBlock(iso: iso, a: Self.mac.a, b: Self.mac.b, tint: .clear)
        IsoBlock(iso: iso, a: Self.model.a, b: Self.model.b, tint: .primary.opacity(0.08), edge: line, isThere: modelSize != nil)
        // The room of the projects. The disk holds the programs too: one ground under both.
        IsoBlock(iso: iso, a: Self.room.a, b: Self.room.b, tint: .primary.opacity(0.04), edge: line, isThere: space != nil)
        if space != nil {
            let ground = iso.shape([(96, 84, 6), (214, 84, 6), (214, 152, 6), (96, 152, 6)])
            ground.fill(Color.iconModel.opacity(0.07))
            ground.stroke(Color.iconModel.opacity(0.4), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
        }
        container(iso, Self.memory, space?.memory)
        container(iso, Self.disk, space?.disk)
        if hasPrograms { container(iso, Self.programs, space?.programs) }
        // What ties a name to its part.
        if !isNarrow { leads(iso).stroke(line, lineWidth: 0.5) }
    }

    private func leads(_ iso: Iso) -> Path {
        var p = Path()
        p.addPath(iso.line(iso.flat(52, 44), iso.flat(132, 64)))
        p.addPath(iso.line(iso.flat(75, 172), iso.flat(170, 142)))
        p.addPath(iso.line(iso.flat(383, 42), iso.flat(352, 66)))
        if hasPrograms { p.addPath(iso.line(iso.flat(386, 192), iso.flat(303, 164))) }
        p.addPath(iso.line(iso.flat(362, 238), iso.flat(282, 212)))
        return p
    }

    /// A glass box, full as far as it is used. Only its edges when nobody can tell how full it is.
    @ViewBuilder private func container(_ iso: Iso, _ box: Box, _ use: Space.Use?) -> some View {
        let (a, b) = box, color = (use?.share ?? 0) > Space.high ? Color.iconWaiting : .iconModel
        let back = [iso.shape([(a.x, a.y, b.z), (b.x, a.y, b.z), (b.x, a.y, a.z), (a.x, a.y, a.z)]), iso.shape([(a.x, a.y, b.z), (a.x, b.y, b.z), (a.x, b.y, a.z), (a.x, a.y, a.z)])]
        ForEach(0..<2, id: \.self) { back[$0].stroke(use == nil ? line : color.opacity(0.55), style: StrokeStyle(lineWidth: 0.75, lineJoin: .round, dash: [3, 3])) }
        if let use {
            // Something always shows: never a box that looks empty while it is not.
            IsoBlock(iso: iso, a: a, b: (b.x, b.y, a.z + (b.z - a.z) * max(0.04, use.share)), tint: color.opacity(0.5), edge: color)
        }
        let sides = iso.sides(a, b)
        ForEach(0..<3, id: \.self) {
            sides[$0].fill((use == nil ? Color.primary : color).opacity(0.04))
            sides[$0].stroke(use == nil ? line : color, style: StrokeStyle(lineWidth: use == nil ? 0.75 : 1, lineJoin: .round, dash: use == nil ? [3, 3] : []))
        }
    }

    // MARK: The words

    @ViewBuilder private func words(_ iso: Iso) -> some View {
        label(.model, Text("AI model"), isNarrow ? nil : modelSize.map { Text($0) }, action: openModel).leading(at: iso.flat(0, 14))
        label(.mac, Text("Your Mac"), space.map { Text("\($0.macMemory / SetupStatus.gib) GB of memory, \($0.macFree / 1_000_000_000) GB of free disk") }).leading(at: iso.flat(0, 232))
        label(.disk, Text("Disk"), used(space?.disk)).leading(at: iso.flat(0, 162))
        onTheRight(label(.memory, Text("Memory"), used(space?.memory)), iso, 387, 28)
        if hasPrograms { onTheRight(label(.programs, Text("Installed programs"), used(space?.programs)), iso, 390, 184) }
        onTheRight(label(.room, Text("Space for all projects"), nil), iso, 366, 232)
    }

    @ViewBuilder private func onTheRight(_ name: PartLabel, _ iso: Iso, _ x: Double, _ y: Double) -> some View {
        if isNarrow { name.trailing(at: iso.flat(Self.size.width, y)) } else { name.leading(at: iso.flat(x, y)) }
    }

    private func used(_ u: Space.Use?) -> Text? { u.map { Text("\($0.used.inGB) of \($0.total.inGB) GB") } }

    private func label(_ piece: Piece, _ title: Text, _ detail: Text?, action: (() -> Void)? = nil) -> PartLabel {
        PartLabel(title: title, detail: detail, alignment: isNarrow && piece != .mac && piece != .model && piece != .disk ? .trailing : .leading, isShown: shown == piece, hint: note(of: piece).text, over: { over in
            if over { overName = piece } else if overName == piece { overName = nil }
            tell()
        }, action: action)
    }

    private func note(of piece: Piece) -> PartNote.Note {
        switch piece {
        case .mac: .init(title: Text("Your Mac"), text: "The model and the projects share its memory and its disk.")
        case .model: .init(title: Text("AI model"), fact: modelSize.map { Text($0) }, text: "It reads your messages and writes the replies. It has its own memory, which you set in “AI model”.")
        case .room: .init(title: Text("Space for all projects"), text: "A closed room inside the Mac, called a virtual machine, where the agent works without touching the rest. Here you choose how large it is.")
        case .memory: .init(title: Text("Memory"), text: "The workbench: it serves while the commands work, then it is free again.")
        case .disk: .init(title: Text("Disk"), text: "The cupboard: files, versions and programs stay here, also when the Mac is off. It takes room on the Mac only as it fills up.")
        case .programs: .init(title: Text("Installed programs"), text: "A shelf of the cupboard, for what the agent installs.")
        }
    }
}
