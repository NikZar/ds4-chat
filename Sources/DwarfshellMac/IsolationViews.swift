import DS4Link
import DwarfshellCore
import SwiftUI

extension AppModel {
    /// What the line and the drawing of a project show, from what the app already holds.
    func isolation(of project: String) -> IsolationStatus {
        let light = isLight(project), on = engine.sessions.on(project), s = settings(project), measured = light ? nil : space.space
        return IsolationStatus(isLight: light, setup: setup.state(project), vmIsOn: measured?.isOn, web: webModes[project],
                               programs: on.count { !$0.isBrowser }, browserIsOn: on.contains(where: \.isBrowser), keys: s.keys.count,
                               doors: s.doors.count, doorsWaiting: s.doors.count(where: \.needsAccess),
                               versions: measured?.isOn == true ? measured?.versions[project] : nil, fullest: measured?.fullest,
                               others: light ? 0 : isolatedProjects.count { $0 != project })
    }

    /// What happens now in the place of a project. Nothing of what the model writes is read here: it would draw at every word.
    func live(of project: String) -> IsolationLive {
        let e = engine
        return IsolationLive(project: project, working: e.activity == .idle ? nil : e.conversation(e.activeConversation)?.project,
                             activity: e.activity, proposal: e.proposal, siteRequests: e.siteRequests)
    }
}

/// Where the project works, in one line under its name: the kind of project, the state of its place and what
/// is on. The drawing opens from it. Autonomy and the web are under the message, and are not said again here.
struct IsolationLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var still
    let project: String
    let visited: VisitedSites
    /// False in a window so low that the drawing would leave no room for the section under it. The choice of the user stays as it is.
    var fits = true
    /// Open until the user closes it: it is what tells an isolated project from a folder.
    @AppStorage("showsIsolation") private var isOpen = true

    var body: some View {
        let s = model.isolation(of: project), live = model.live(of: project)
        VStack(alignment: .leading, spacing: 0) {
            IsolationBar(status: s, isOpen: isOpen && fits, fits: fits) { withAnimation(still ? nil : .snappy(duration: 0.25)) { isOpen.toggle() } } show: { model.show($0) }
            if isOpen, fits {
                IsolationDrawing(status: s, name: name, section: model.section(of: project), shows: pictured, live: live, liveWords: live.work == nil ? nil : words,
                                 reached: visited.fresh.map { .init(t: $0.t, allowed: $0.allowed) }, phase: frozen) { part in
                    if let section = part.section { model.show(section) } else { model.openSettings(.space) }
                }
                    .padding(.horizontal, 16).padding(.bottom, 6).transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(.separator.opacity(0.6)).frame(height: 0.5) }
        // When the drawing shows, and each time the agent comes to rest, it says what is true now: a request leaves a new copy of the files.
        // No timer: the rest of the app keeps the states.
        .task(id: isOpen ? "\(project) \(model.engine.isAtRest)" : nil) {
            guard isOpen else { return }
            await model.setup.refresh(project)
            if !model.isLight(project), model.engine.isAtRest, !model.setup.isPreparing { await model.space.measure() }
        }
    }

    /// Only the app that makes the pictures of the guide shows a note without a pointer.
    private var pictured: IsolationDrawing.Piece? {
        #if SHOTS
        Pictured.shared.piece
        #else
        nil
        #endif
    }

    /// The same app stops what moves at one moment, so that two runs give the same pictures.
    private var frozen: Double? {
        #if SHOTS
        0.35
        #else
        nil
        #endif
    }

    /// What the chat says of the work under way, in the same words.
    private var words: Text? {
        let e = model.engine
        if let step = ActivityLine.step(e) { return step }
        return e.activity == .answering ? Text("Writing the reply…") : ActivityLine.words(e).map { Text(verbatim: $0) }
    }

    /// The name on the place of the project: its title, or the folder of a light one.
    private var name: String {
        model.settings(project).lightFolder.map { URL(filePath: $0).lastPathComponent } ?? model.title(project)
    }

}

#if SHOTS
/// For the pictures of the guide: the part whose note shows, where nothing can point.
@MainActor @Observable final class Pictured {
    static let shared = Pictured()
    var piece: IsolationDrawing.Piece?
    /// Set to open the window of the section in front, as "Open in a window" does.
    var opens = false
}
#endif

/// The line itself. It takes only the status, like the drawing.
struct IsolationBar: View {
    let status: IsolationStatus
    let isOpen: Bool
    /// False when the window has no room for the drawing: then the line does not open, and says why.
    var fits = true
    let toggle: () -> Void
    let show: (ProjectSection) -> Void

    var body: some View {
        // What is on always shows. In a narrow panel the keys give way first, then the doors: both have their icon below.
        ViewThatFits(in: .horizontal) {
            row(keys: true, doors: true)
            row(keys: false, doors: true)
            row(keys: false, doors: false)
        }
        .font(.callout).padding(.leading, 16).padding(.trailing, 10).frame(height: 34)
    }

    private func row(keys: Bool, doors: Bool) -> some View {
        let s = status
        return HStack(spacing: 6) {
            // Not disabled when the drawing has no room: a dimmed line would read as a project that is off.
            Button { if fits { toggle() } } label: {
                HStack(spacing: 7) {
                    mark(s.tone).frame(width: 10)
                    Text(s.isLight ? "Light project" : "Isolated project").lineLimit(1)
                    Text(verbatim: "·").foregroundStyle(.tertiary)
                    Text(s.place.words).foregroundStyle(s.tone == .attention ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).lineLimit(1).layoutPriority(1)
                    Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary).rotationEffect(.degrees(isOpen ? 90 : 0)).opacity(fits ? 1 : 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain).foregroundStyle(.secondary)
            .help(s.place.why.map { Text(verbatim: $0) } ?? (!fits ? Text("The window is too low for the drawing: make it taller to see it") : isOpen ? Text("Hide the drawing") : Text("Show the drawing")))
            .accessibilityValue(isOpen ? "Open" : "Closed")
            Spacer(minLength: 4)
            if s.programs > 0 { Counter(section: .programs, count: s.programs, isOn: true) { show(.programs) } }
            if s.browserIsOn { Counter(section: .browser, count: nil, isOn: true) { show(.browser) } }
            if keys, s.keys > 0 { Counter(section: .keys, count: s.keys) { show(.keys) } }
            if doors, s.doors > 0 { Counter(section: .doors, count: s.doors, needsLook: s.doorsWaiting > 0) { show(.doors) } }
        }
    }

    @ViewBuilder private func mark(_ tone: IsolationStatus.Tone) -> some View {
        switch tone {
        case .good: Circle().fill(.green).frame(width: 8, height: 8)
        case .attention: Circle().fill(.orange).frame(width: 8, height: 8)
        case .unknown: Circle().fill(.secondary.opacity(0.5)).frame(width: 8, height: 8)
        case .busy: ProgressView().controlSize(.mini)
        }
    }

}

private extension IsolationStatus.Place {
    var words: LocalizedStringResource {
        switch self {
        case .ready: "Ready"
        case .checking: "Checking…"
        case .waiting: "In line"
        case .preparing: "Preparing…"
        case .off: "Off"
        case .missingVM: "No virtual machine"
        case .deleting: "Deleting…"
        }
    }

    /// What the place itself says, in full.
    var why: String? {
        switch self {
        case .preparing(let w), .off(let w), .missingVM(let w): w
        case .ready, .checking, .waiting, .deleting: nil
        }
    }
}

/// One thing that is on or is there, with the icon of its section: a click opens it.
private struct Counter: View {
    let section: ProjectSection
    let count: Int?
    var isOn = false
    var needsLook = false
    var small = false
    /// In the drawing: the pointer came or left. The note under the drawing says the rest, so no other help shows.
    var over: ((Bool) -> Void)?
    let action: () -> Void
    @State private var isOver = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(jelly: section.icon, plain: !isOn, hex: section.ink, size: small ? 12 : 14)
                if let count { Text(count.formatted()).font(.caption.monospacedDigit()) }
            }
            .padding(.horizontal, small ? 4 : 6).frame(height: small ? 18 : 22)
            .background(.primary.opacity(isOver ? 0.1 : 0.05), in: .rect(cornerRadius: small ? 6 : 7))
            .overlay(alignment: .topTrailing) { if needsLook { Circle().fill(.orange).frame(width: 6, height: 6).offset(x: 2, y: -2) } }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).onHover { isOver = $0; over?($0) }
        .help(over == nil ? Text(section.title) : Text(verbatim: "")).accessibilityLabel(Text(section.title))
        .accessibilityValue(needsLook ? Text("Needs a look") : count.map { Text($0.formatted()) } ?? Text("On"))
    }
}

// MARK: The drawing

private typealias Spot = (x: Double, y: Double, z: Double)

/// Turns the places of the scene, measured on the ground and in height, into points of the drawing.
private struct Iso {
    /// The drawing is made for this size, and grows with the panel.
    static let size = CGSize(width: 300, height: 205)
    let k: Double

    func point(_ s: Spot) -> CGPoint { CGPoint(x: (150 + (s.x - s.y) * 0.866) * k, y: (30 + (s.x + s.y) * 0.5 - s.z) * k) }
    /// A point of the flat page, where the words are.
    func flat(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * k, y: y * k) }
    func shape(_ spots: [Spot]) -> Path { var p = Path(); p.addLines(spots.map(point)); p.closeSubpath(); return p }
    /// The three sides one sees of a box: left, right, top.
    func sides(_ a: Spot, _ b: Spot) -> [Path] {
        [shape([(a.x, b.y, b.z), (b.x, b.y, b.z), (b.x, b.y, a.z), (a.x, b.y, a.z)]),
         shape([(b.x, a.y, b.z), (b.x, b.y, b.z), (b.x, b.y, a.z), (b.x, a.y, a.z)]),
         shape([(a.x, a.y, b.z), (b.x, a.y, b.z), (b.x, b.y, b.z), (a.x, b.y, b.z)])]
    }
    func outline(_ a: Spot, _ b: Spot) -> Path { var p = Path(); for s in sides(a, b) { p.addPath(s) }; return p }
    /// Only the edge of a box against what is behind it, in one line: a dash that runs around it meets no side twice.
    func rim(_ a: Spot, _ b: Spot) -> Path {
        shape([(a.x, a.y, b.z), (b.x, a.y, b.z), (b.x, a.y, a.z), (b.x, b.y, a.z), (a.x, b.y, a.z), (a.x, b.y, b.z)])
    }
    func line(_ from: CGPoint, _ to: CGPoint) -> Path { var p = Path(); p.move(to: from); p.addLine(to: to); return p }
}

/// One side of something. Solid when it is there; a dashed outline when it is off, missing or not known yet.
private struct Side: View {
    let path: Path
    var tint = Color.primary.opacity(0.05)
    var shade = 0.0
    var edge = Color.primary.opacity(0.3)
    var isThere = true

    var body: some View {
        ZStack {
            ZStack {
                // What is behind must not show through.
                path.fill(Color(nsColor: .textBackgroundColor))
                path.fill(tint)
                path.fill(Color.black.opacity(shade))
            }
            .opacity(isThere ? 1 : 0)
            path.stroke(edge, style: StrokeStyle(lineWidth: 0.75, lineJoin: .round, dash: isThere ? [] : [3, 3]))
        }
    }
}

private struct Block: View {
    let iso: Iso
    let a: Spot
    let b: Spot
    var tint = Color.primary.opacity(0.05)
    var edge = Color.primary.opacity(0.3)
    var isThere = true

    var body: some View {
        let s = iso.sides(a, b)
        ZStack {
            Side(path: s[0], tint: tint, shade: 0.06, edge: edge, isThere: isThere)
            Side(path: s[1], tint: tint, shade: 0.12, edge: edge, isThere: isThere)
            Side(path: s[2], tint: tint, edge: edge, isThere: isThere)
        }
    }
}

/// The name of a part, and what is known about it. A click opens its section, where it has one.
private struct PartLabel: View {
    let title: Text
    var detail: Text?
    var detailStyle = AnyShapeStyle(.secondary)
    var alignment = HorizontalAlignment.leading
    var width: Double?
    var lines = 2
    /// The note of this part is showing.
    var isShown = false
    /// For who does not point: what the note says.
    var hint: Text?
    var over: (Bool) -> Void = { _ in }
    var action: (() -> Void)?

    var body: some View {
        let words = VStack(alignment: alignment, spacing: 0) {
            title.font(.subheadline).foregroundStyle(isShown ? HierarchicalShapeStyle.primary : .secondary)
                .multilineTextAlignment(alignment == .leading ? .leading : .trailing).lineLimit(lines).truncationMode(.middle)
            if let detail { detail.font(.caption.monospacedDigit()).foregroundStyle(detailStyle).lineLimit(1) }
        }
        .frame(width: width.map { CGFloat($0) }, alignment: alignment == .leading ? .leading : .trailing)
        Group {
            if let action { Button(action: action) { words.contentShape(.rect) }.buttonStyle(.plain) } else { words.contentShape(.rect) }
        }
        .onHover(perform: over).accessibilityHint(hint ?? Text(verbatim: ""))
    }
}

private extension View {
    /// The top left corner at a point of the drawing. Nothing moves the other parts.
    func leading(at p: CGPoint) -> some View { fixedSize().offset(x: p.x, y: p.y) }
    /// The top right corner at a point of the drawing.
    func trailing(at p: CGPoint) -> some View { fixedSize().frame(width: p.x, alignment: .trailing).offset(y: p.y) }
}

/// The place of a project, drawn: what is inside the wall, what is outside, and the one way to the Internet.
/// It takes only the status and what happens now, so every part is a state the app already holds. At rest nothing moves;
/// while the agent works in the project, a dashed line runs where the work is.
/// Pointing at a part says, under the drawing, what it is and what the app knows of it.
struct IsolationDrawing: View {
    /// Where a click leads: a section of the panel, or the space of the virtual machine in the settings.
    struct Part: Equatable {
        var section: ProjectSection?
        static let space = Part()
        static func section(_ s: ProjectSection) -> Part { Part(section: s) }
    }
    /// What the pointer can be on. Not every piece leads somewhere.
    enum Piece: Hashable, CaseIterable { case mac, app, machine, others, place, program, versions, way, keys, doors, internet }
    let status: IsolationStatus
    let name: String
    /// The section that is open in the panel: its part of the drawing has its colour.
    var section: ProjectSection?
    /// A piece whose note shows without the pointer: to draw the note where nothing can point.
    var shows: Piece?
    /// What happens now, and what the chat says of it.
    var live = IsolationLive()
    var liveWords: Text?
    /// The latest site the project reached, or was refused, after the panel began to look.
    struct Reached: Equatable { var t: Double; var allowed: Bool }
    var reached: Reached?
    /// A fixed moment in place of the clock: for the pictures, and where nothing may move.
    var phase: Double?
    /// An access shown without a list to read it from, allowed or refused: to draw it at a fixed moment.
    var passes: Bool?
    let open: (Part) -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.self) private var environment
    /// An access that has just been seen, and when: it runs once along the way out.
    @State private var passing: (allowed: Bool, since: Date)?
    /// The pointer is on a part of the drawing, or on a name above it. A name wins: it is in front.
    @State private var overDrawing: Piece?
    @State private var overName: Piece?

    private var shown: Piece? { overName ?? overDrawing ?? shows }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { g in
                let iso = Iso(k: g.size.width / Iso.size.width), regions = regions(iso)
                ZStack(alignment: .topLeading) {
                    // What is drawn takes no click: one layer above it knows which part is under the pointer, for the note and for the click.
                    Group {
                        if status.isLight { lightScene(iso) } else { isolatedScene(iso) }
                        if let shown, let mark = regions.first(where: { $0.piece == around(shown) })?.shape {
                            mark.stroke(around(shown) == .way && status.isOpenToTheWeb ? .orange : self.section(of: shown)?.color ?? Color.primary.opacity(0.75),
                                        style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                        }
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                    // What moves is on layers of its own, which the system animates: the app draws nothing again for it.
                    // At rest there are none.
                    let pulses = pulses(iso)
                    if !pulses.isEmpty { PulseLayers(pulses: pulses).allowsHitTesting(false).accessibilityHidden(true) }
                    Color.clear.contentShape(.rect)
                        .onContinuousHover { phase in
                            var now: Piece?
                            if case .active(let p) = phase { now = regions.first { $0.shape.contains(p) }?.piece }
                            if now != overDrawing { overDrawing = now }
                        }
                        .onTapGesture { p in
                            if let piece = regions.first(where: { $0.shape.contains(p) })?.piece, let part = part(of: piece) { open(part) }
                        }
                        .pointerStyle(overDrawing.flatMap(part(of:)) == nil ? nil : .link)
                        .accessibilityHidden(true)
                    if status.isLight { lightWords(iso) } else { isolatedWords(iso) }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                .animation(still ? nil : .easeInOut(duration: 0.3), value: status)
            }
            .aspectRatio(Iso.size.width / Iso.size.height, contentMode: .fit)
            PartNote(note: shown.map(note(of:)) ?? now)
        }
        // What was reached before the panel looked is not news; the list says which access is.
        // Not at a fixed moment: the pictures would show it or not by the clock.
        .onChange(of: reached) { _, new in if let new, phase == nil { passing = (new.allowed, .now) } }
        .task(id: passing?.since) {
            guard passing != nil else { return }
            try? await Task.sleep(for: .seconds(Pulse.passage + 0.3))
            if !Task.isCancelled { passing = nil }
        }
        .frame(maxWidth: 400).frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain).accessibilityLabel(Text("Where the agent works"))
    }

    // MARK: Colours

    private var line: Color { .primary.opacity(0.3) }
    /// The edge of the place: orange when it needs you, warm while it is being prepared.
    private var placeEdge: Color {
        switch status.tone {
        case .good, .unknown: line
        case .attention: .orange
        case .busy: .iconCommand
        }
    }
    private var wall: Color { fill(.place) ?? .primary.opacity(0.05) }
    /// The line to the Internet: green through the way out, orange when the web is open.
    private var way: Color { status.isOpenToTheWeb ? .orange : .green }
    /// The open web stays orange whatever is lit: it must not be forgotten.
    private var wayFill: Color { status.isOpenToTheWeb ? Color.orange.opacity(0.28) : fill(.way) ?? .primary.opacity(0.1) }
    private var wayEdge: Color { status.isOpenToTheWeb ? Color.orange.opacity(0.8) : ink(.way) ?? Color.green.opacity(0.8) }
    private func fill(_ part: Piece) -> Color? { ink(part)?.opacity(0.4) }

    // MARK: The parts under the pointer

    /// The parts of the scene, the ones in front first: the first that holds a point is the one under the pointer.
    private func regions(_ iso: Iso) -> [(piece: Piece, shape: Path)] {
        var all: [(Piece, Path)] = []
        if status.isLight {
            if status.hasSomethingOn { all.append((.program, iso.outline((100, 102, 0), (116, 118, 16)))) }
            all.append((.place, iso.outline((52, 62, 0), (130, 132, 12))))
            all.append((.way, iso.outline((110, 34, 0), (126, 48, 22))))
            all.append((.versions, iso.outline((16, 96, 0), (36, 120, 10))))
        } else {
            if status.hasSomethingOn { all.append((.program, iso.outline((100, 104, 8), (116, 120, 24)))) }
            // The workshop is open towards who looks: its two walls at the back, and its floor.
            var workshop = iso.shape([(62, 74, 36), (62, 132, 36), (62, 132, 8), (62, 74, 8)])
            workshop.addPath(iso.shape([(62, 74, 36), (128, 74, 36), (128, 74, 8), (62, 74, 8)]))
            workshop.addPath(iso.shape([(62, 74, 8), (128, 74, 8), (128, 132, 8), (62, 132, 8)]))
            all.append((.place, workshop))
            all.append((.way, iso.outline((108, 54, 8), (128, 70, 46))))
            all.append((.versions, iso.outline((36, 100, 8), (56, 124, 18))))
            if status.others > 0 { all.append((.others, iso.outline((36, 128, 8), (52, 140, 18)))) }
        }
        all.append((.app, iso.outline((10, 12, 0), (40, 36, 10))))
        if !status.isLight { all.append((.machine, iso.outline((30, 50, 0), (140, 142, 8)))) }
        all.append((.mac, iso.outline((0, 0, -6), (150, 150, 0))))
        return all.map { (piece: $0.0, shape: $0.1) }
    }

    /// The part of the scene to mark for a piece that is only a name: the keys are at the way out, the doors start from the app.
    private func around(_ piece: Piece) -> Piece {
        switch piece {
        case .keys: .way
        case .doors: .app
        default: piece
        }
    }

    private func part(of piece: Piece) -> Part? {
        piece == .machine ? .space : section(of: piece).map { .section($0) }
    }

    /// The section a piece belongs to, and whose colour it takes.
    private func section(of piece: Piece) -> ProjectSection? {
        switch piece {
        case .place: .files
        case .program: status.programs > 0 ? .programs : .browser
        case .versions: .versions
        case .way: .sites
        case .keys: .keys
        case .doors: .doors
        case .mac, .app, .machine, .others, .internet: nil
        }
    }

    /// The colour of a part of the scene, when it has one: the part under the pointer, and the one of the open section.
    /// At rest the parts are grey, so that the colour says where you are.
    private func ink(_ part: Piece) -> Color? {
        if let shown, around(shown) == part, let s = self.section(of: shown) { return s.color }
        guard let section else { return nil }
        let piece: Piece? = switch section {
        case .files: .place
        case .programs: status.programs > 0 ? .program : nil
        case .browser: status.browserIsOn && status.programs == 0 ? .program : nil
        case .versions: .versions
        case .sites: .way
        case .keys: status.keys > 0 ? .keys : nil
        case .doors: status.doors > 0 ? .doors : nil
        case .activity, .repository: nil
        }
        return piece.map(around) == part ? section.color : nil
    }

    private func over(_ piece: Piece) -> (Bool) -> Void {
        { isOver in
            if isOver { overName = piece } else if overName == piece { overName = nil }
        }
    }

    // MARK: What happens now

    /// The part where the work is.
    private var working: Piece? {
        switch live.work {
        case nil: nil
        case .model, .asking: .app
        case .command: .place
        case .program: status.hasSomethingOn ? .program : .place
        case .door: .doors
        case .saving, .restoring: .versions
        }
    }

    /// With nothing under the pointer, the note says what happens: a site that waits for an answer first.
    private var now: PartNote.Note? {
        if let site = live.asked { return .init(title: Text(verbatim: site), fact: Text("Now"), warns: true, text: "Waiting for your answer") }
        guard let working else { return nil }
        var note = note(of: working)
        note.fact = Text("Now")
        note.warns = live.work == .asking
        if let liveWords { note.text = liveWords }
        return note
    }

    /// The same for a drawing of a given width, to look at them without a window.
    func pulses(width: Double) -> [Pulse] { pulses(Iso(k: width / Iso.size.width)) }

    /// The edge of a part, in one line, for what runs around it.
    private func rim(_ piece: Piece, _ iso: Iso) -> Path? {
        let light = status.isLight
        return switch piece {
        case .app: iso.rim((10, 12, 0), (40, 36, 10))
        case .program: status.hasSomethingOn ? (light ? iso.rim((100, 102, 0), (116, 118, 16)) : iso.rim((100, 104, 8), (116, 120, 24))) : nil
        case .way: light ? iso.rim((110, 34, 0), (126, 48, 22)) : iso.rim((108, 54, 8), (128, 70, 46))
        case .versions: light ? iso.rim((16, 96, 0), (36, 120, 10)) : iso.rim((36, 100, 8), (56, 124, 18))
        // The workshop is open towards who looks: the top of its two walls, and the front of its floor.
        case .place: light ? iso.rim((52, 62, 0), (130, 132, 12))
            : iso.shape([(62, 132, 8), (62, 132, 36), (62, 74, 36), (128, 74, 36), (128, 74, 8), (128, 132, 8)])
        default: nil
        }
    }

    /// What runs where the work is. The colours are those of the app's icon: the model, a command, a question for you.
    /// A running dash says that something is happening; a still one, that it waits for you.
    /// Where nothing may run, or at a fixed moment, each line stands at one place.
    fileprivate func pulses(_ iso: Iso) -> [Pulse] {
        let fixed = still || phase != nil
        // At a fixed moment a stretch is where it would be then; where motion is reduced, halfway.
        let along: Double? = fixed ? phase.map { ($0 * 4 / Pulse.lap).truncatingRemainder(dividingBy: 1) } ?? 0.5 : nil
        let model = Color.iconModel.resolve(in: environment), command = Color.iconCommand.resolve(in: environment), waiting = Color.iconWaiting.resolve(in: environment)
        let light = status.isLight
        let place = light ? iso.point((91, 97, 0)) : iso.point((95, 103, 8)), copies = light ? iso.point((26, 108, 10)) : iso.point((46, 112, 18))
        let top = iso.point(light ? (118, 41, 22) : (118, 62, 46))
        var all: [Pulse] = []
        func around(_ piece: Piece, _ color: Color.Resolved, runs: Bool = true) {
            if let rim = rim(piece, iso) { all.append(Pulse(path: rim, color: color, kind: .dash(runs: runs && !fixed))) }
        }
        func run(_ line: Path, _ color: Color.Resolved) {
            all.append(Pulse(path: line, color: color, kind: .track))
            all.append(Pulse(path: line, color: color, kind: .stretch(at: along)))
        }
        switch live.work {
        case nil: break
        case .model: around(.app, model)
        case .asking: around(.app, waiting, runs: false)
        case .command: around(.place, command)
        case .program: around(status.hasSomethingOn ? .program : .place, command)
        case .door: run(iso.line(iso.point((40, 20, 8)), iso.flat(252, 26)), command)
        case .saving:
            around(.versions, command)
            run(iso.line(place, copies), command)
        case .restoring:
            around(.place, command)
            run(iso.line(copies, place), command)
        }
        // A site that waits for your answer is held at the way out.
        if live.asked != nil { around(.way, waiting, runs: false) }
        if let passing = passing ?? passes.map({ (allowed: $0, since: Date.distantPast) }) {
            let at: Double? = fixed ? phase ?? 0.5 : nil
            // Allowed, it runs to the Internet. Refused, it stops at the way out.
            if passing.allowed { all.append(Pulse(path: iso.line(top, iso.flat(258, 34)), color: Color.green.resolve(in: environment), kind: .pass(since: passing.since, at: at))) }
            else if let rim = rim(.way, iso) { all.append(Pulse(path: rim, color: Color.orange.resolve(in: environment), kind: .flash(since: passing.since, at: at))) }
        }
        return all
    }

    // MARK: What the note says

    /// What a piece is, in one or two sentences, and what the app knows of it now. Only from the status.
    func note(of piece: Piece) -> PartNote.Note {
        let light = status.isLight
        switch piece {
        case .mac:
            return .init(title: Text("Your Mac"), text: light
                ? "The agent works here, with the tools of the Mac. Only the rules of macOS hold it: for code you do not trust, use an isolated project."
                : "No folder of the Mac is shared with the virtual machine. Only you can copy files between the two.")
        case .app:
            return .init(title: Text(verbatim: "Dwarfshell"),
                         text: "It shows you every command, and asks when the project says so. The doors to other services start from here, not from where the agent works.")
        case .machine:
            // Only a missing virtual machine is known to be so: an environment that is off says nothing of the machine.
            if case .missingVM = status.place { return down(Text("Virtual machine")) }
            return .init(title: Text("Virtual machine"), fact: status.fullest.map { Text("\($0.formatted(.percent.precision(.fractionLength(0)))) full") },
                         warns: status.isNearlyFull, text: "Another computer inside the Mac, one for all the isolated projects. Each project has its own workshop in it.")
        case .others:
            return .init(title: Text("Other projects"), fact: Text(status.others.formatted()),
                         text: "Each isolated project has its own workshop in the same virtual machine. From one, the others cannot be reached.")
        case .place:
            if !status.isUp { return down(Text(verbatim: name)) }
            return .init(title: Text(verbatim: name), text: light
                ? "The folder you chose, on the Mac. Each command runs in a fence of macOS: it changes only this folder and its caches, and reads only macOS besides."
                : "The workshop of the project. The agent's commands run only here, and see only the folder of the project.")
        case .program:
            if status.programs == 0 {
                return .init(title: Text("Browser"), fact: Text("On"), text: "The agent's browser: a Chromium without a window, in the workshop. It is never your browser.")
            }
            return .init(title: Text("Programs"), fact: Text("\(status.programs) running programs"),
                         text: "A program stays on between one request and the next, until it ends or is stopped. What it writes is in “Programs”.")
        case .versions:
            return .init(title: Text("Versions"), fact: status.versions.map { Text("\($0) of \(Space.versionsKept)") }, text: light
                ? "A copy of the folder before each request, kept in the app's own data: the agent cannot reach it."
                : "A copy of the files before each request, kept outside the workshop: the agent cannot reach it.")
        case .way:
            if light {
                return .init(title: Text("Sites"), text: "A filter in the app is the only way out. It asks you for every new site, and a yes covers both reading and sending.")
            }
            let only = String(localized: "The only way from the workshop to the Internet.")
            guard let web = status.web else { return .init(title: Text("Sites"), words: only) }
            return .init(title: Text(web.title), warns: web == .open, words: only + " " + String(localized: web.detail))
        case .keys:
            return .init(title: Text("Keys"), fact: Text(status.keys.formatted()),
                         text: "The keys stay in the keychain of the Mac. Each joins a request only on its way out, towards its site: the agent uses it without seeing it.")
        case .doors:
            return .init(title: Text("Doors"), fact: status.doorsWaiting > 0 ? Text("Needs a look") : Text(status.doors.formatted()), warns: status.doorsWaiting > 0,
                         text: "A door lets the agent use a service such as Notion or Figma. The call starts from the app, which asks you first for the actions you have not unlocked.")
        case .internet:
            return .init(title: Text("Internet"), text: light
                ? "A command reaches only the sites you allowed, through the filter of the app, and only at public addresses."
                : "From the workshop nothing reaches it directly, nor the Mac, the local network or the other projects: everything passes through the one way out.")
        }
    }

    /// The place is not ready: its note says why, in the words of the place itself.
    private func down(_ title: Text) -> PartNote.Note {
        let fact = Text(status.place.words)
        if let why = status.place.why { return .init(title: title, fact: fact, warns: status.tone == .attention, words: why) }
        switch status.place {
        case .waiting: return .init(title: title, fact: fact, text: "In line: another project is being prepared")
        case .deleting: return .init(title: title, fact: fact, text: "Deleting the project…")
        default: return .init(title: title, fact: fact, text: "The app is looking at the environment of the project.")
        }
    }

    private func label(_ piece: Piece, _ title: Text, detail: Text? = nil, detailStyle: AnyShapeStyle = AnyShapeStyle(.secondary),
                       alignment: HorizontalAlignment = .leading, width: Double? = nil, lines: Int = 2) -> PartLabel {
        PartLabel(title: title, detail: detail, detailStyle: detailStyle, alignment: alignment, width: width, lines: lines, isShown: shown == piece,
                  hint: note(of: piece).text, over: over(piece), action: part(of: piece).map { part in { open(part) } })
    }

    // MARK: An isolated project

    @ViewBuilder private func isolatedScene(_ iso: Iso) -> some View {
        let up = status.isUp
        // The Mac, and the app on it.
        Block(iso: iso, a: (0, 0, -6), b: (150, 150, 0), tint: .clear)
        Block(iso: iso, a: (10, 12, 0), b: (40, 36, 10), tint: fill(.app) ?? Color.iconModel.opacity(0.3), edge: ink(.app) ?? line)
        // The virtual machine, one for all the projects.
        Block(iso: iso, a: (30, 50, 0), b: (140, 142, 8), tint: .primary.opacity(0.06), edge: placeEdge, isThere: up)
        // The copies of the files, out of the agent's reach.
        Block(iso: iso, a: (36, 100, 8), b: (56, 124, 18), tint: fill(.versions) ?? .primary.opacity(0.08), edge: ink(.versions) ?? line, isThere: up)
        // The only way out, with the keys: in the wall, not in the workshop.
        Block(iso: iso, a: (108, 54, 8), b: (128, 70, 46), tint: wayFill, edge: up ? wayEdge : line, isThere: up)
        // The workshop of this project: two walls at the back, open towards who looks.
        Side(path: iso.shape([(62, 74, 36), (62, 132, 36), (62, 132, 8), (62, 74, 8)]), tint: wall, shade: 0.04, edge: ink(.place) ?? line, isThere: up)
        Side(path: iso.shape([(62, 74, 36), (128, 74, 36), (128, 74, 8), (62, 74, 8)]), tint: wall, shade: 0.1, edge: ink(.place) ?? line, isThere: up)
        Side(path: iso.shape([(62, 74, 8), (128, 74, 8), (128, 132, 8), (62, 132, 8)]), tint: wall, edge: ink(.place) ?? line, isThere: up)
        Block(iso: iso, a: (72, 90, 8), b: (88, 106, 18), tint: .primary.opacity(0.1)).opacity(up ? 1 : 0)
        Block(iso: iso, a: (100, 104, 8), b: (116, 120, 24), tint: fill(.program) ?? .primary.opacity(0.16), edge: ink(.program) ?? .green)
            .opacity(status.hasSomethingOn ? 1 : 0)
        // The other projects have a workshop each, in the same virtual machine.
        if status.others > 0 { Block(iso: iso, a: (36, 128, 8), b: (52, 140, 18), isThere: false) }
        ways(iso, from: (118, 62, 46))
        // What ties a name to its part.
        iso.line(iso.flat(60, 146), iso.flat(96, 137)).stroke(line, lineWidth: 0.5)
        iso.line(iso.flat(222, 164), iso.flat(160, 148)).stroke(line, lineWidth: 0.5)
        iso.line(iso.flat(50, 80), iso.flat(84, 92)).stroke(line, lineWidth: 0.5)
    }

    /// To the Internet: from the way out of the project, and from the app for the doors.
    @ViewBuilder private func ways(_ iso: Iso, from top: Spot) -> some View {
        iso.line(iso.point(top), iso.flat(258, 34)).stroke(way, lineWidth: 1).opacity(status.isUp ? 1 : 0)
        iso.line(iso.point((40, 20, 8)), iso.flat(252, 26))
            .stroke(status.doorsWaiting > 0 ? Color.orange : line, style: StrokeStyle(lineWidth: 1, dash: status.doorsWaiting > 0 ? [3, 3] : []))
            .opacity(status.doors > 0 ? 1 : 0)
    }

    @ViewBuilder private func isolatedWords(_ iso: Iso) -> some View {
        shared(iso)
        label(.machine, Text("Virtual machine"), detail: status.fullest.map { Text("\($0.formatted(.percent.precision(.fractionLength(0)))) full") },
              detailStyle: status.isNearlyFull ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).leading(at: iso.flat(4, 148))
        label(.way, status.web.map { Text($0.title) } ?? Text("Sites"), width: 80 * iso.k).leading(at: iso.flat(220, 64))
        if status.keys > 0 {
            Counter(section: .keys, count: status.keys, small: true, over: over(.keys)) { open(.section(.keys)) }.leading(at: iso.flat(220, 96))
        }
    }

    // MARK: A light project

    @ViewBuilder private func lightScene(_ iso: Iso) -> some View {
        let up = status.isUp, fence = up ? ink(.place) ?? Color.primary.opacity(0.5) : placeEdge
        Block(iso: iso, a: (0, 0, -6), b: (150, 150, 0), tint: .clear)
        Block(iso: iso, a: (10, 12, 0), b: (40, 36, 10), tint: fill(.app) ?? Color.iconModel.opacity(0.3), edge: ink(.app) ?? line)
        Block(iso: iso, a: (16, 96, 0), b: (36, 120, 10), tint: fill(.versions) ?? .primary.opacity(0.08), edge: ink(.versions) ?? line, isThere: up)
        // The filter of the app: lower than a wall.
        Block(iso: iso, a: (110, 34, 0), b: (126, 48, 22), tint: wayFill, edge: up ? wayEdge : line, isThere: up)
        // The folder, on the Mac itself, and the fence of macOS around it: a line, not a wall.
        Side(path: iso.shape([(52, 62, 0), (130, 62, 0), (130, 132, 0), (52, 132, 0)]), tint: wall, edge: .clear, isThere: up)
        Side(path: iso.shape([(52, 62, 12), (52, 132, 12), (52, 132, 0), (52, 62, 0)]), edge: fence, isThere: false)
        Side(path: iso.shape([(52, 62, 12), (130, 62, 12), (130, 62, 0), (52, 62, 0)]), edge: fence, isThere: false)
        Block(iso: iso, a: (66, 80, 0), b: (82, 96, 10), tint: .primary.opacity(0.1)).opacity(up ? 1 : 0)
        Block(iso: iso, a: (100, 102, 0), b: (116, 118, 16), tint: fill(.program) ?? .primary.opacity(0.16), edge: ink(.program) ?? .green)
            .opacity(status.hasSomethingOn ? 1 : 0)
        Side(path: iso.shape([(52, 132, 12), (130, 132, 12), (130, 132, 0), (52, 132, 0)]), edge: fence, isThere: false)
        Side(path: iso.shape([(130, 62, 12), (130, 132, 12), (130, 132, 0), (130, 62, 0)]), edge: fence, isThere: false)
        ways(iso, from: (118, 41, 22))
        iso.line(iso.flat(222, 164), iso.flat(168, 146)).stroke(line, lineWidth: 0.5)
        iso.line(iso.flat(50, 80), iso.flat(70, 88)).stroke(line, lineWidth: 0.5)
    }

    @ViewBuilder private func lightWords(_ iso: Iso) -> some View {
        shared(iso)
        label(.way, Text("Sites"), width: 80 * iso.k).leading(at: iso.flat(236, 94))
    }

    // MARK: The words both have

    @ViewBuilder private func shared(_ iso: Iso) -> some View {
        label(.app, Text(verbatim: "Dwarfshell")).leading(at: iso.flat(60, 28))
        label(.internet, Text("Internet")).trailing(at: iso.flat(300, 8))
        label(.mac, Text("Your Mac")).leading(at: iso.flat(4, 188))
        if status.doors > 0 {
            Counter(section: .doors, count: status.doors, needsLook: status.doorsWaiting > 0, small: true, over: over(.doors)) { open(.section(.doors)) }
                .leading(at: iso.flat(186, 6))
        }
        label(.versions, Text("Versions"), detail: status.versions.map { Text("\($0) of \(Space.versionsKept)") }).leading(at: iso.flat(4, 60))
        label(.place, Text(verbatim: name), alignment: .trailing, width: 124 * iso.k, lines: 1).trailing(at: iso.flat(300, 164))
        HStack(spacing: 4) {
            if status.programs > 0 { Counter(section: .programs, count: status.programs, isOn: true, small: true, over: over(.program)) { open(.section(.programs)) } }
            if status.browserIsOn { Counter(section: .browser, count: nil, isOn: true, small: true, over: over(.program)) { open(.section(.browser)) } }
        }
        .trailing(at: iso.flat(300, 180))
    }
}

/// Under the drawing: what the part under the pointer is. Its room is always there, so nothing below moves.
struct PartNote: View {
    struct Note {
        var title: Text
        var fact: Text?
        /// The fact is something to look at.
        var warns = false
        var text: Text

        init(title: Text, fact: Text? = nil, warns: Bool = false, text: LocalizedStringResource) {
            (self.title, self.fact, self.warns, self.text) = (title, fact, warns, Text(text))
        }
        /// With words that are already in the language of the app.
        init(title: Text, fact: Text? = nil, warns: Bool = false, words: String) {
            (self.title, self.fact, self.warns, self.text) = (title, fact, warns, Text(verbatim: words))
        }
    }
    /// The room for a title and four lines: the longest note, in the narrowest panel.
    static let height = 70.0
    let note: Note?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let note {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    note.title.font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 4)
                    if let fact = note.fact {
                        fact.font(.caption.monospacedDigit()).foregroundStyle(note.warns ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).lineLimit(1).layoutPriority(1)
                    }
                }
                note.text.font(.caption).foregroundStyle(.secondary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Point at a part of the drawing to see what it is.").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: Self.height, maxHeight: Self.height, alignment: .topLeading)
        .accessibilityHidden(note == nil)
    }
}
