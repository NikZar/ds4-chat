import DwarfshellCore
import SwiftUI

extension Int {
    /// Sizes of the VM, in the units in which they are chosen.
    var inGB: String { (Double(self) / Double(1 << 30)).formatted(.number.precision(.fractionLength(0...1))) }
}

/// A ring that follows the fullest of the projects' memory and disks.
struct SpaceGauge: View {
    @Environment(AppModel.self) private var model
    @State private var isOpen = false
    @State private var hovering = false

    var body: some View {
        let share = model.space.space?.fullest
        Button { isOpen.toggle() } label: {
            ZStack {
                Circle().stroke(.primary.opacity(0.14), lineWidth: 3)
                if let share {
                    Circle().trim(from: 0, to: max(0.03, share)).stroke(share > Space.high ? Color.iconWaiting : .iconModel, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
            .frame(width: 16, height: 16).frame(width: 34, height: 34)
            .background(.primary.opacity(hovering ? 0.08 : 0), in: .rect(cornerRadius: 9))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("Memory and disk").accessibilityLabel("Memory and disk")
        .accessibilityValue(share.map { $0.formatted(.percent.precision(.fractionLength(0))) } ?? "")
        .popover(isPresented: $isOpen, arrowEdge: .top) { SpacePanel { isOpen = false } }
        // At the start, and whenever the agent or a preparation ends.
        .task(id: model.engine.isAtRest && !model.setup.isPreparing) {
            if model.engine.isAtRest, !model.setup.isPreparing { await model.space.measure() }
        }
    }
}

struct SpacePanel: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Memory and disk").font(.headline)
                Spacer()
                Button { close(); model.openSettings(.space) } label: {
                    HStack(spacing: 4) { Text("Manage"); Image(systemName: "arrow.right").font(.caption.weight(.semibold)) }
                }
                .buttonStyle(.plain).foregroundStyle(Color.iconModel)
            }
            if let s = model.space.space { SpaceUse(space: s) } else { SpaceMissing() }
        }
        .font(.callout)
        .padding(16)
        .frame(width: 360)
        .task { await model.space.measure() }
    }
}

/// Why there is nothing to show.
private struct SpaceMissing: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.space.isMissing { Text("The virtual machine does not exist yet. The first project creates it, with 4 GB of memory and 30 GB of disk.") }
            else if let p = model.space.problem { Text(verbatim: p) }
            else { HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Measuring…") } }
        }
        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

/// How full each part is, with what it means when it is nearly full. In the panel of the ring.
struct SpaceUse: View {
    @Environment(AppModel.self) private var model
    let space: Space
    /// The versions of a light project are on the Mac, and not in what is measured of the virtual machine.
    @State private var light: (project: String, versions: Int)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let step = model.space.step {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(step.label) }.foregroundStyle(.secondary)
            } else if !space.isOn {
                Text("The virtual machine is off: how much is used is known only when it is on.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let u = space.memory { row("Memory", u) }
            if let u = space.disk { row("Disk: files, versions and installed programs", u) }
            if let u = space.programs { row("Installed programs, on the same disk", u) }
            if space.savesNoVersions { notice("Little disk is left: the versions of the projects are no longer saved.") }
            Divider()
            if let p = model.current?.project {
                if model.isLight(p) {
                    line("Saved versions of \(model.title(p))", light?.project == p ? Text("\(light?.versions ?? 0) of \(Space.versionsKept)") : Text(verbatim: "…"))
                        // Again when a request ends: each one may save a version.
                        .task(id: "\(p) \(model.engine.isAtRest)") { light = (p, await model.light.versions(of: p)) }
                } else if space.isOn {
                    line("Saved versions of \(model.title(p))", Text("\(space.versions[p] ?? 0) of \(Space.versionsKept)"))
                }
            }
            line("Free on the Mac", Text("\(space.macFree / 1_000_000_000) GB"))
            if space.macIsLow { notice("The Mac's disk is almost full: the projects may stop working before their space ends.") }
        }
    }

    private func row(_ name: LocalizedStringKey, _ u: Space.Use) -> some View {
        VStack(spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(name)
                Spacer(minLength: 10)
                Text("\(u.used.inGB) of \(u.total.inGB) GB").foregroundStyle(.secondary).monospacedDigit()
            }
            UseBar(use: u)
        }
        .accessibilityElement(children: .combine)
    }

    private func line(_ name: LocalizedStringKey, _ value: Text) -> some View {
        HStack { Text(name).lineLimit(1); Spacer(minLength: 10); value.monospacedDigit() }.foregroundStyle(.secondary)
            .accessibilityElement(children: .combine)
    }

    private func notice(_ text: LocalizedStringKey) -> some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(jelly: .warning) }
    }
}

/// How full one part is.
private struct UseBar: View {
    let use: Space.Use

    var body: some View {
        GeometryReader { g in
            Capsule().fill(use.share > Space.high ? Color.iconWaiting : .iconModel).frame(width: max(6, g.size.width * use.share))
        }
        .frame(height: 6).background(.primary.opacity(0.1), in: .capsule).accessibilityHidden(true)
    }
}

private extension Workshop.ResizeStep {
    var label: LocalizedStringResource {
        switch self {
        case .stopping: "Turning off the virtual machine…"
        case .changing: "Changing the space…"
        case .starting: "Turning on the virtual machine…"
        }
    }
}

/// The user chooses, reads what it involves, and only then confirms.
struct SpaceSettings: View {
    @Environment(AppModel.self) private var model
    @State private var memory = 0
    @State private var disk = 0
    @State private var programs = 0
    @State private var confirming = false
    @State private var problem: String?
    /// What the pointer is on, in the drawing or in the rows: both show it.
    @State private var inDrawing: SpaceDrawing.Piece?
    @State private var inRows: SpaceDrawing.Piece?
    private var shown: SpaceDrawing.Piece? {
        #if SHOTS
        inDrawing ?? inRows ?? Pictured.shared.space
        #else
        inDrawing ?? inRows
        #endif
    }

    var body: some View {
        let s = model.space.space, step = model.space.step
        let new = s.map { SpaceSize(memory: memory, disk: disk, programs: $0.size.programs == nil ? nil : programs) }
        Form {
            Section {
                SpaceDrawing(space: s, modelSize: model.library.current.map { model.size(bytes: ModelTuning.bytes($0.path) ?? 0, inMemory: model.modelBytes) },
                             shown: shown, over: { inDrawing = $0 }) { model.openSettings(.model) }
                if let s { choices(s) } else { SpaceMissing() }
            } header: { Text("Space for all projects") } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let s, !s.isOn, step == nil { GroupNote("The virtual machine is off: how much is used is known only when it is on.") }
                    if s != nil { GroupNote("Only sizes that fit on this Mac are offered.") }
                    GroupNote("A light project works in a folder of the Mac, and does not use this space.")
                }
            }
        }
        .settingsForm()
        // Before the first measure is read, the sizes here are still zero.
        .settingsBar(isShown: step != nil || (memory > 0 && new != s?.size)) {
            if let s, let new {
                let restarts = s.isOn && (new.memory != s.size.memory || new.disk != s.size.disk)
                let grows = new.disk != s.size.disk || new.programs != s.size.programs
                PendingBar(text: step?.label ?? (restarts ? "These sizes need the virtual machine to restart." : "These sizes are not in use yet."), isWorking: step != nil) {
                    if step == nil {
                        Button("Undo Changes") { reset(); problem = nil }
                        Button("Apply…") { confirming = true }.buttonStyle(.borderedProminent).disabled(!s.allows(new))
                            .confirmationDialog("Change the space for the projects?", isPresented: $confirming) {
                                Button(restarts ? "Change and Restart" : "Change") { apply(new) }
                            } message: { Text(message(restarts: restarts, grows: grows)) }
                    }
                }
            }
        }
        .task { await model.space.measure() }
        .onChange(of: model.space.space?.size, initial: true) { reset() }
    }

    private func reset() {
        guard let s = model.space.space?.size else { return }
        memory = s.memory; disk = s.disk; programs = s.programs ?? 0
    }

    @ViewBuilder private func choices(_ s: Space) -> some View {
        Group {
            Picker(selection: $memory) { sizes(s.memoryChoices, memory) } label: {
                Text("Memory")
                Text("It serves while the commands work, and is free again when they end.")
                use(s.memory)
                if s.leavesLittle(memory: memory, model: model.modelBytes) { RowWarning("With this much, little is left for the model: replies may become very slow.") }
            }
            .modifier(row(.memory))
            Picker(selection: $disk) { sizes(s.diskChoices, disk) } label: {
                Text("Disk")
                Text("The files of the projects and their saved versions stay here. It can grow, never shrink.")
                use(s.disk)
                if s.savesNoVersions { RowWarning("Little disk is left: the versions of the projects are no longer saved.") }
                if s.macIsLow { RowWarning("The Mac's disk is almost full: the projects may stop working before their space ends.") }
            }
            .modifier(row(.disk))
            .onChange(of: disk) { if !s.programChoices(disk: disk).contains(programs) { programs = s.size.programs ?? 0 } }
            if s.size.programs != nil {
                Picker(selection: $programs) { sizes(s.programChoices(disk: disk), programs) } label: {
                    Text("Installed programs")
                    Text("The part of the disk for what the agent installs. It can grow, never shrink.")
                    use(s.programs)
                }
                .modifier(row(.programs))
            }
            if let problem { RowWarning(verbatim: problem) }
        }
        .disabled(model.space.step != nil)
    }

    /// How much of it is taken. Nothing while the virtual machine is off: only it knows.
    @ViewBuilder private func use(_ u: Space.Use?) -> some View {
        if let u {
            VStack(alignment: .leading, spacing: 4) {
                UseBar(use: u)
                RowDetail("\(u.used.inGB) of \(u.total.inGB) GB in use").monospacedDigit()
            }
            .padding(.top, 5)
        }
    }

    private func row(_ piece: SpaceDrawing.Piece) -> PointedRow {
        PointedRow(isShown: shown == piece) { over in
            if over { inRows = piece } else if inRows == piece { inRows = nil }
        }
    }

    private func sizes(_ all: [Int], _ chosen: Int) -> some View {
        // The chosen one stays in the list while a new measure changes it.
        ForEach(Set(all + [chosen]).sorted(), id: \.self) { Text("\($0) GB").tag($0) }
    }

    private func message(restarts: Bool, grows: Bool) -> String {
        [restarts ? String(localized: "The virtual machine restarts: for a minute or two no project can run commands. Files and chats stay, but programs left running stop.") : nil,
         grows ? String(localized: "What grows cannot be made smaller again.") : nil].compactMap(\.self).joined(separator: "\n\n")
    }

    private func apply(_ new: SpaceSize) {
        problem = nil
        Task { do { try await model.resizeSpace(to: new) } catch {
            // The user may have gone back to the chats meanwhile.
            if model.settingsPage == .space { problem = error.localizedDescription } else { model.alert = error.localizedDescription }
        } }
    }
}

/// A row that is also a part of the drawing: lit when the pointer is on either.
private struct PointedRow: ViewModifier {
    let isShown: Bool
    let over: (Bool) -> Void

    func body(content: Content) -> some View {
        content.contentShape(.rect).onHover(perform: over).listRowBackground(isShown ? Color.iconModel.opacity(0.1) : nil)
    }
}
