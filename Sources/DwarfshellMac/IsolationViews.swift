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
        @Bindable var model = model
        let s = model.isolation(of: project), live = model.live(of: project)
        VStack(alignment: .leading, spacing: 0) {
            IsolationBar(status: s, isOpen: isOpen && fits, fits: fits) { withAnimation(still ? nil : .snappy(duration: 0.25)) { isOpen.toggle() } } show: { model.show($0) }
            if isOpen, fits {
                IsolationDrawing(status: s, name: name, section: model.section(of: project), shows: pictured, live: live, liveWords: live.work == nil ? nil : words, liveIcon: live.icon(while: model.engine.activity, browser: model.engine.proposal?.addsBrowser == true),
                                 reached: visited.fresh.map { .init(t: $0.t, allowed: $0.allowed) }, phase: frozen, turn: $model.drawingTurn) { part in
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
    /// The same, in "Memory and disk".
    var space: SpaceDrawing.Piece?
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
    enum Piece: Hashable, CaseIterable { case mac, app, machine, others, place, files, program, versions, way, keys, doors, internet }
    let status: IsolationStatus
    let name: String
    /// The section that is open in the panel: its part of the drawing has its colour.
    var section: ProjectSection?
    /// A piece whose note shows without the pointer: to draw the note where nothing can point.
    var shows: Piece?
    /// What happens now, and what the chat says of it.
    var live = IsolationLive()
    var liveWords: Text?
    var liveIcon: Jelly?
    /// The latest site the project reached, or was refused, after the panel began to look.
    struct Reached: Equatable { var t: Double; var allowed: Bool }
    var reached: Reached?
    /// A fixed moment in place of the clock: for the pictures, and where nothing may move.
    var phase: Double?
    /// An access shown without a list to read it from, allowed or refused: to draw it at a fixed moment.
    var passes: Bool?
    /// How far the hand has turned the scene. It stays as it is left.
    @Binding var turn: Double
    let open: (Part) -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.self) private var environment
    /// An access that has just been seen, and when: it runs once along the way out.
    @State private var passing: (allowed: Bool, since: Date)?
    /// The pointer is on a part of the drawing, or on a name above it. A name wins: it is in front.
    @State private var overDrawing: Piece?
    @State private var overName: Piece?
    /// The hand is on the scene, or the scene is on its way back: the names wait for it to stand still.
    @GestureState private var isPulled = false
    @State private var goesBack = false
    /// The turn when the pull began.
    @State private var pulledFrom: Double?

    private var shown: Piece? { overName ?? overDrawing ?? shows }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { g in
                let width = g.size.width
                Turning(turn: turn) { turn in
                    let iso = Iso(k: g.size.width / Iso.size.width, turn: turn), regions = regions(iso)
                    ZStack(alignment: .topLeading) {
                        // What is drawn takes no click: one layer above it knows which part is under the pointer, for the note and for the click.
                        Group {
                            scene(iso)
                            if let shown, let mark = regions.first(where: { $0.piece == around(shown) })?.shape {
                                mark.stroke(around(shown) == .way && status.isOpenToTheWeb ? .orange : self.section(of: shown)?.color ?? Color.primary.opacity(0.75),
                                            style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                                // What is on stands in front of the files: their mark must not cross it.
                                if shown == .files, status.hasSomethingOn, inside(iso).last == .program {
                                    iso.outline(box(.program).a, box(.program).b).fill(.background)
                                    block(.program, iso)
                                }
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
                            // A click moves less than this, so it still opens a section.
                            .gesture(DragGesture(minimumDistance: 5)
                                .updating($isPulled) { _, pulled, _ in pulled = true }
                                .onChanged { g in
                                    let from = pulledFrom ?? turn
                                    if pulledFrom == nil { (pulledFrom, overDrawing, overName) = (from, nil, nil) }
                                    self.turn = Iso.turn(from: from, pull: g.translation.width, width: width)
                                })
                            .pointerStyle(isPulled ? .grabActive : overDrawing.flatMap(part(of:)) == nil ? .grabIdle : .link)
                            .accessibilityHidden(true)
                        words(iso)
                    }
                }
                .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                .animation(still ? nil : .easeInOut(duration: 0.3), value: status)
            }
            .aspectRatio(Iso.size.width / Iso.size.height, contentMode: .fit)
            PartNote(note: shown.map(marked) ?? now, height: PartNote.cardHeight, isCard: true)
        }
        // Also when the pull is taken away. Left almost where it began, the scene takes its place again.
        .onChange(of: isPulled) { _, pulled in
            guard !pulled else { return }
            pulledFrom = nil
            if turn != 0, abs(turn) < Iso.nearlyHome { goBack() }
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

    /// To the view it has at first, the short way.
    private func goBack() {
        (overDrawing, overName) = (nil, nil)
        guard !still else { turn = 0; return }
        goesBack = true
        withAnimation(.spring(duration: 0.6, bounce: 0.15)) { turn = 0 } completion: { goesBack = false }
    }
    private var standsStill: Bool { !isPulled && !goesBack }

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
    /// The line to the Internet: green through the way out, orange when the web is open.
    private var way: Color { status.isOpenToTheWeb ? .orange : .green }
    /// The open web stays orange whatever is lit: it must not be forgotten.
    private var wayFill: Color { status.isOpenToTheWeb ? Color.orange.opacity(0.28) : fill(.way) ?? .primary.opacity(0.1) }
    private var wayEdge: Color { status.isOpenToTheWeb ? Color.orange.opacity(0.8) : ink(.way) ?? Color.green.opacity(0.8) }
    private func fill(_ part: Piece) -> Color? { ink(part)?.opacity(0.4) }

    // MARK: The parts under the pointer

    /// Where each part stands. A piece that is only a name has no place of its own.
    private func box(_ piece: Piece) -> Iso.Box {
        let light = status.isLight
        return switch piece {
        case .mac, .internet: ((0, 0, -6), (150, 150, 0))
        case .app, .doors: ((10, 12, 0), (40, 36, 10))
        case .machine: ((30, 50, 0), (140, 142, 8))
        case .others: ((36, 128, 8), (52, 140, 18))
        case .versions: light ? ((16, 96, 0), (36, 120, 10)) : ((36, 100, 8), (56, 124, 18))
        case .way, .keys: light ? ((110, 34, 0), (126, 48, 22)) : ((108, 54, 8), (128, 70, 46))
        case .place: light ? ((52, 62, 0), (130, 132, 12)) : ((62, 74, 8), (128, 132, 36))
        case .files: light ? ((66, 80, 0), (82, 96, 10)) : ((72, 90, 8), (88, 106, 18))
        case .program: light ? ((100, 102, 0), (116, 118, 16)) : ((100, 104, 8), (116, 120, 24))
        }
    }
    /// What stands on the Mac, and what stands in the place: the parts behind first, for the side one looks from.
    private func outside(_ iso: Iso) -> [Piece] {
        sorted([.app] + (status.isLight ? [] : [.machine]) + [.versions, .way, .place] + (status.others > 0 ? [.others] : []), iso)
    }
    private func inside(_ iso: Iso) -> [Piece] { sorted((status.isUp ? [.files] : []) + (status.hasSomethingOn ? [.program] : []), iso) }
    private func sorted(_ pieces: [Piece], _ iso: Iso) -> [Piece] { iso.backToFront(pieces.map { ($0, box($0)) }) }

    /// The parts of the scene, the ones in front first: the first that holds a point is the one under the pointer.
    /// One sees through the place, so a block behind its glass comes before it.
    private func regions(_ iso: Iso) -> [(piece: Piece, shape: Path)] {
        let blocks = outside(iso).filter { $0 != .place && $0 != .machine }
        let all = inside(iso).reversed() + blocks.reversed() + [.place] + (status.isLight ? [] : [.machine]) + [.mac]
        return all.map { ($0, iso.outline(box($0).a, box($0).b)) }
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
        case .place, .files: .files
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
        // The files show only in a place that is ready: until then the place stands for them.
        case .files: status.isUp ? .files : .place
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
    /// It has the colour of the line that runs in the drawing, and the icon of what is being done.
    private var now: PartNote.Note? {
        if let site = live.asked {
            return .init(title: Text(verbatim: site), fact: Text("Now"), warns: true, text: "Waiting for your answer").marked(liveIcon ?? .globe, IsolationLive.waiting, isLive: true)
        }
        guard let working, let work = live.work else { return nil }
        var note = note(of: working)
        note.fact = Text("Now")
        note.warns = work == .asking
        if let liveWords { note.text = liveWords }
        return note.marked(liveIcon, work.hex, isLive: true)
    }
    /// The note of a part under the pointer, with the icon and the colour of the section it opens.
    private func marked(_ piece: Piece) -> PartNote.Note {
        let note = note(of: piece)
        if piece == .way, status.isOpenToTheWeb { return note.marked(.warning, IsolationLive.waiting) }
        return section(of: piece).map { note.marked($0.icon, $0.tint) } ?? note
    }

    /// The same for a drawing of a given width, to look at them without a window.
    func pulses(width: Double) -> [Pulse] { pulses(Iso(k: width / Iso.size.width)) }

    /// The edge of a part, in one line, for what runs around it.
    private func rim(_ piece: Piece, _ iso: Iso) -> Path? {
        piece == .program && !status.hasSomethingOn ? nil : iso.rim(box(piece).a, box(piece).b)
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
        let top = iso.point(wayTop)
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
        case .files:
            return .init(title: Text("Files"), text: light
                ? "What is in the folder, on the Mac itself: the agent works on these files, not on copies."
                : "The files the agent works on, kept in the workshop. What you add from the Mac is a copy, and only you can save one back.")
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
                return .init(title: Text("Firewall"), text: "A filter in the app is the only way out. It asks you for every new site, and a yes covers both reading and sending.")
            }
            let only = String(localized: "The only way from the workshop to the Internet.")
            guard let web = status.web else { return .init(title: Text("Firewall"), words: only) }
            return .init(title: Text("Firewall"), fact: Text(web.title), warns: web == .open, words: only + " " + String(localized: web.detail))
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
                       alignment: HorizontalAlignment = .leading, width: Double? = nil, lines: Int = 2, detailLines: Int = 1) -> PartLabel {
        PartLabel(title: title, detail: detail, detailStyle: detailStyle, alignment: alignment, width: width, lines: lines, detailLines: detailLines, isShown: shown == piece,
                  hint: note(of: piece).text, over: over(piece), action: part(of: piece).map { part in { open(part) } })
    }

    // MARK: The scene

    @ViewBuilder private func scene(_ iso: Iso) -> some View {
        block(.mac, iso)
        ForEach(outside(iso), id: \.self) { piece in
            if piece == .place { place(iso) } else { block(piece, iso) }
        }
        ways(iso)
    }

    private func block(_ piece: Piece, _ iso: Iso) -> some View {
        let up = status.isUp, box = box(piece)
        let (tint, edge, isThere): (Color, Color, Bool) = switch piece {
        case .app: (fill(.app) ?? Color.iconModel.opacity(0.3), ink(.app) ?? line, true)
        // The virtual machine, one for all the projects.
        case .machine: (.primary.opacity(0.06), placeEdge, up)
        // The copies of the files, out of the agent's reach.
        case .versions: (fill(.versions) ?? .primary.opacity(0.08), ink(.versions) ?? line, up)
        // The only way out, with the keys: beside the workshop, not in it. In a light project, the filter of the app: lower.
        case .way: (wayFill, up ? wayEdge : line, up)
        case .files: (fill(.files) ?? .primary.opacity(0.1), ink(.files) ?? line, true)
        // What is on: a program, or the agent's browser.
        case .program: (fill(.program) ?? .primary.opacity(0.16), ink(.program) ?? .green, true)
        // The other projects have a workshop each, in the same virtual machine.
        case .others: (.primary.opacity(0.05), line, false)
        case .mac, .place, .keys, .doors, .internet: (.clear, line, true)
        }
        return IsoBlock(iso: iso, a: box.a, b: box.b, tint: tint, edge: edge, isThere: isThere)
    }

    /// Where the agent works: a box of glass, closed on every side and with all in sight, whatever side one looks from.
    /// A light project has a fence of macOS in place of the glass: a dashed line, not a wall.
    @ViewBuilder private func place(_ iso: Iso) -> some View {
        let up = status.isUp, light = status.isLight, box = box(.place), lit = ink(.place)
        let edge = light ? (up ? lit ?? Color.primary.opacity(0.5) : placeEdge) : lit ?? Color.primary.opacity(0.4)
        let solid = up && !light, style = StrokeStyle(lineWidth: 0.75, lineJoin: .round, dash: solid ? [] : [3, 3])
        let back = iso.inside(box.a, box.b), front = iso.sides(box.a, box.b)
        if up { back[2].fill(lit?.opacity(0.35) ?? .primary.opacity(0.05)) }
        ForEach(0..<2, id: \.self) {
            if solid { back[$0].fill(lit?.opacity(0.16) ?? .primary.opacity(0.05)) }
            back[$0].stroke(edge.opacity(solid ? 0.6 : 1), style: style)
        }
        ForEach(inside(iso), id: \.self) { block($0, iso) }
        ForEach(0..<2, id: \.self) {
            if solid { front[$0].fill(lit?.opacity(0.1) ?? .primary.opacity(0.03)) }
            // The two sides in front share an edge, which is drawn twice and crosses what is inside.
            front[$0].stroke(solid && lit == nil ? Color.primary.opacity(0.2) : edge, style: style)
        }
    }

    private var wayTop: Spot { status.isLight ? (118, 41, 22) : (118, 62, 46) }
    /// To the Internet: from the way out of the project, and from the app for the doors.
    @ViewBuilder private func ways(_ iso: Iso) -> some View {
        iso.line(iso.point(wayTop), iso.flat(258, 34)).stroke(way, lineWidth: 1).opacity(status.isUp ? 1 : 0)
        iso.line(iso.point((40, 20, 8)), iso.flat(252, 26))
            .stroke(status.doorsWaiting > 0 ? Color.orange : line, style: StrokeStyle(lineWidth: 1, dash: status.doorsWaiting > 0 ? [3, 3] : []))
            .opacity(status.doors > 0 ? 1 : 0)
    }

    // MARK: The words

    private static let named: [Piece] = [.app, .versions, .way, .machine, .place]

    /// The Internet and the Mac are at the corners, out of the way of the scene: they always show. The other names show when it stands still.
    @ViewBuilder private func words(_ iso: Iso) -> some View {
        label(.internet, Text("Internet")).trailing(at: iso.flat(300, 8))
        label(.mac, Text("Your Mac")).leading(at: iso.flat(4, 188))
        if standsStill {
            ZStack(alignment: .topLeading) {
                if abs(iso.turn) < Iso.byHand { wordsByHand(iso) } else { wordsAround(iso) }
                if status.doors > 0 {
                    Counter(section: .doors, count: status.doors, needsLook: status.doorsWaiting > 0, small: true, over: over(.doors)) { open(.section(.doors)) }
                        .leading(at: iso.flat(186, 6))
                }
                if iso.turn != 0 {
                    Button("Back to the first view", jelly: .undo, plain: true, size: 13) { goBack() }
                        .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary).help("Back to the first view").leading(at: iso.flat(4, 8))
                }
            }
            .transition(.opacity.animation(still ? nil : .easeInOut(duration: 0.2)))
        }
    }

    /// At first, and turned only a little: each name in the room chosen for it.
    @ViewBuilder private func wordsByHand(_ iso: Iso) -> some View {
        leads(iso).stroke(line, lineWidth: 0.5).allowsHitTesting(false)
        name(.app, iso).leading(at: iso.flat(60, 28, with: (25, 24, 10)))
        name(.versions, iso).leading(at: iso.flat(4, 60))
        name(.place, iso, isLeft: false).trailing(at: iso.flat(300, 164))
        if status.isLight {
            name(.way, iso).leading(at: iso.flat(236, 94, with: wayTop))
        } else {
            name(.way, iso).leading(at: iso.flat(220, 64, with: wayTop))
            name(.machine, iso).leading(at: iso.flat(4, 148))
        }
    }

    /// What ties a name to its part, where the names have the places chosen by hand.
    private func leads(_ iso: Iso) -> Path {
        var p = Path()
        if status.isLight {
            p.addPath(iso.line(iso.flat(222, 164), iso.point((126.39, 105.61, 0))))
            p.addPath(iso.line(iso.flat(50, 80), iso.point((21.81, 114.19, 10))))
        } else {
            p.addPath(iso.line(iso.flat(60, 146), iso.point((79.65, 142, 3.83))))
            p.addPath(iso.line(iso.flat(222, 164), iso.point((131.77, 120.23, 8))))
            p.addPath(iso.line(iso.flat(50, 80), iso.point((41.9, 118.1, 18))))
        }
        return p
    }

    /// Turned more than that: each name where there is room, with a line to its part.
    @ViewBuilder private func wordsAround(_ iso: Iso) -> some View {
        let parts = Self.named.filter { $0 != .machine || !status.isLight }.map { (piece: $0, at: end(of: $0, iso)) }
        let places = room(iso).places(for: parts.map { .init(id: $0.piece, size: size(of: $0.piece), title: titleWidth(of: $0.piece), part: $0.at) })
        ForEach(parts, id: \.piece) { part in
            if let place = places[part.piece] {
                iso.line(place.lead, part.at).stroke(line, lineWidth: 0.5).allowsHitTesting(false)
                let name = name(part.piece, iso, isLeft: place.isLeft)
                if place.isLeft { name.leading(at: place.frame.origin) } else { name.trailing(at: CGPoint(x: place.frame.maxX, y: place.frame.minY)) }
            }
        }
    }

    /// The page as it is for the names: what is taken, and what is better left in sight.
    private func room(_ iso: Iso) -> IsoNames<Piece> {
        let corner = iso.flat(300, 205), mac = box(.mac)
        var taken = [CGRect(x: corner.x - 54, y: 0, width: 54, height: iso.flat(0, 36).y), CGRect(x: 0, y: iso.flat(0, 188).y, width: 64, height: 18), CGRect(x: 0, y: iso.flat(0, 8).y, width: 24, height: 18)]
        if status.doors > 0 { taken.append(CGRect(origin: iso.flat(186, 6), size: CGSize(width: 40, height: 18))) }
        let blocks = (outside(iso).filter { $0 != .machine && $0 != .others } + inside(iso)).map { iso.rim(box($0).a, box($0).b) }
        return IsoNames(page: CGRect(x: iso.flat(4, 0).x, y: 4, width: iso.flat(296, 0).x, height: corner.y - 4), taken: taken, ground: iso.rim(mac.a, mac.b), blocks: blocks)
    }

    /// The point of a part its name leads to. Of a ground the corner that is clear of what stands on it, and near.
    private func end(of piece: Piece, _ iso: Iso) -> CGPoint {
        let (a, b) = box(piece)
        if piece == .machine || piece == .place {
            // The edge of it that is nearest to who looks, a little inside.
            let low = piece == .machine ? (a.z + b.z) / 2 : a.z
            let corners: [Spot] = [(a.x, a.y, low), (b.x, a.y, low), (b.x, b.y, low), (a.x, b.y, low)]
            let front = corners.map(iso.point).sorted { $0.y > $1.y }
            let side = piece == .machine ? front[1] : front[0], other = piece == .machine ? front[0] : front[2]
            return CGPoint(x: side.x + (other.x - side.x) * 0.2, y: side.y + (other.y - side.y) * 0.2)
        }
        return iso.point(((a.x + b.x) / 2, (a.y + b.y) / 2, b.z))
    }

    /// The room a name takes, in points: words do not grow with the drawing. Measured, because every language has its own.
    private func size(of piece: Piece) -> CGSize {
        let title = titleWidth(of: piece)
        func two(_ detail: String?) -> CGSize { CGSize(width: max(title, detail.map { Self.width($0, .caption1) } ?? 0), height: detail == nil ? 15 : 28) }
        switch piece {
        case .versions: return two(status.versions.map { String(localized: "\($0) of \(Space.versionsKept)") })
        case .machine: return two(status.fullest.map { String(localized: "\($0.formatted(.percent.precision(.fractionLength(0)))) full") })
        case .way:
            let detail = status.web.map { Self.width(String(localized: $0.title), .caption1) } ?? 0
            return CGSize(width: min(Self.wayWidth, max(title, detail, 36)), height: 15 + (detail == 0 ? 0 : detail > Self.wayWidth ? 27 : 14) + (status.keys > 0 ? 23 : 0))
        case .place: return CGSize(width: max(title, status.hasSomethingOn ? 64 : 0), height: 15 + (status.hasSomethingOn ? 21 : 0))
        default: return two(nil)
        }
    }
    private func titleWidth(of piece: Piece) -> Double {
        switch piece {
        case .versions: Self.width(String(localized: "Versions"), .subheadline)
        case .machine: Self.width(String(localized: "Virtual machine"), .subheadline)
        case .way: Self.width(String(localized: "Firewall"), .subheadline)
        case .place: min(Self.placeWidth, Self.width(name, .subheadline))
        default: Self.width("Dwarfshell", .subheadline)
        }
    }
    private static func width(_ words: String, _ style: NSFont.TextStyle) -> Double {
        ceil((words as NSString).size(withAttributes: [.font: NSFont.preferredFont(forTextStyle: style)]).width) + 1
    }
    private static let wayWidth = 92.0, placeWidth = 108.0

    @ViewBuilder private func name(_ piece: Piece, _ iso: Iso, isLeft: Bool = true) -> some View {
        let byHand = abs(iso.turn) < Iso.byHand, side: HorizontalAlignment = isLeft ? .leading : .trailing
        switch piece {
        case .app: label(.app, Text(verbatim: "Dwarfshell"), alignment: side)
        case .versions: label(.versions, Text("Versions"), detail: status.versions.map { Text("\($0) of \(Space.versionsKept)") }, alignment: side)
        case .machine:
            label(.machine, Text("Virtual machine"), detail: status.fullest.map { Text("\($0.formatted(.percent.precision(.fractionLength(0)))) full") },
                  detailStyle: status.isNearlyFull ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary), alignment: side)
        case .way:
            // The keys come after the words, which take one more line in a narrow panel.
            VStack(alignment: side, spacing: 5) {
                label(.way, Text("Firewall"), detail: status.web.map { Text($0.title) },
                      detailStyle: status.isOpenToTheWeb ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary), alignment: side, width: byHand ? 80 * iso.k : Self.wayWidth, detailLines: 2)
                if status.keys > 0 {
                    Counter(section: .keys, count: status.keys, small: true, over: over(.keys)) { open(.section(.keys)) }
                }
            }
        case .place:
            VStack(alignment: side, spacing: 3) {
                label(.place, Text(verbatim: self.name), alignment: side, width: byHand ? 124 * iso.k : Self.placeWidth, lines: 1)
                HStack(spacing: 4) {
                    if status.programs > 0 { Counter(section: .programs, count: status.programs, isOn: true, small: true, over: over(.program)) { open(.section(.programs)) } }
                    if status.browserIsOn { Counter(section: .browser, count: nil, isOn: true, small: true, over: over(.program)) { open(.section(.browser)) } }
                }
            }
        default: EmptyView()
        }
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
        var icon: Jelly?
        /// The colour of the icon and of the edge, when the note has one.
        var hex: String?
        /// It says what happens now, not what a part is.
        var isLive = false

        func marked(_ icon: Jelly?, _ hex: String, isLive: Bool = false) -> Note {
            var n = self
            (n.icon, n.hex, n.isLive) = (icon, hex, isLive)
            return n
        }

        init(title: Text, fact: Text? = nil, warns: Bool = false, text: LocalizedStringResource) {
            (self.title, self.fact, self.warns, self.text) = (title, fact, warns, Text(text))
        }
        /// With words that are already in the language of the app.
        init(title: Text, fact: Text? = nil, warns: Bool = false, words: String) {
            (self.title, self.fact, self.warns, self.text) = (title, fact, warns, Text(verbatim: words))
        }
    }
    /// The room for a title and four lines: the longest note, in the narrowest panel, with the edges of the card.
    static let cardHeight = 92.0
    let note: Note?
    var height: Double
    /// In a card of its own, whose edge has the colour of what the note is about.
    var isCard = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let words = Group {
            if let note, note.isLive {
                // Few words, to be seen from the corner of the eye while one reads the chat.
                HStack(spacing: 12) {
                    if let icon = note.icon { Image(jelly: icon, hex: note.hex, size: 28).accessibilityHidden(true) }
                    VStack(alignment: .leading, spacing: 2) {
                        title(note)
                        note.text.font(.callout).foregroundStyle(.secondary).lineLimit(3)
                    }
                }
            } else if let note {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        if let icon = note.icon { Image(jelly: icon, hex: note.hex, size: 16).accessibilityHidden(true) }
                        title(note)
                    }
                    note.text.font(.caption).foregroundStyle(.secondary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("Point at a part of the drawing to see what it is.").font(.caption).foregroundStyle(.tertiary)
            }
        }
        .accessibilityHidden(note == nil)
        if isCard { card(words) } else { words.frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading) }
    }

    private func title(_ note: Note) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            note.title.font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if let fact = note.fact {
                fact.font(.caption.monospacedDigit()).foregroundStyle(note.warns ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary)).lineLimit(1).layoutPriority(1)
            }
        }
    }

    private func card(_ words: some View) -> some View {
        let color = note?.hex.flatMap(Color.init(hex:)), isLive = note?.isLive == true, shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return words.padding(.horizontal, 12).padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: note == nil ? .center : isLive ? .leading : .topLeading)
            .background(color?.opacity(isLive ? 0.12 : 0.05) ?? .primary.opacity(0.03), in: shape)
            .overlay { shape.strokeBorder(color?.opacity(isLive ? 1 : 0.5) ?? .primary.opacity(0.1), lineWidth: isLive ? 1.5 : 1) }
            // Only when one thing gives way to another: the words change many times while one goes on.
            .animation(still ? nil : .easeInOut(duration: 0.2), value: note?.hex)
    }
}

/// How the note under the drawing shows what happens.
extension IsolationLive {
    /// The colours of the app's icon, as for the lines that run in the drawing: the model, a command, a question for you.
    static let waiting = "FFA866"
    func icon(while activity: ChatEngine.Activity, browser: Bool = false) -> Jelly? {
        if asked != nil { return .globe }
        return switch work {
        case nil: nil
        case .model: switch activity {
            case .reading: .knowledge
            case .answering: .edit
            case .compacting: .package
            default: .brain
            }
        case .asking: .approval
        case .command: browser ? .globe : .terminal
        case .program: .rocket
        case .door: .puzzle
        case .saving: .history
        case .restoring: .undo
        }
    }
}
extension IsolationLive.Work {
    var hex: String {
        switch self {
        case .model: "339CFF"
        case .asking: IsolationLive.waiting
        case .command, .program, .door, .saving, .restoring: "F5C24D"
        }
    }
}
