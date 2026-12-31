import DwarfshellCore
import SwiftUI

/// The models on this Mac: which one answers, those that wait, those that are arriving.
struct ModelsSections: View {
    @Environment(AppModel.self) private var model
    @State private var deletes: ModelVersion?
    /// Grows when files are deleted from here, so that the lists look at the disk again.
    @State private var looks = 0

    var body: some View {
        @Bindable var model = model
        let _ = looks
        let library = model.library, d = model.downloader
        let installed = ModelVersion.allCases.filter { library.isInstalled($0.file) }
        let started = ModelVersion.allCases.filter { v in !installed.contains(v) && ((d.isBusy && d.file == v.file) || ModelDownloader.partial(v.file, in: library.folder) > 0) }
        Section {
            // One of the user's own, that the app does not know.
            if let u = library.current, !installed.contains(where: { library.isCurrent($0.file) }) {
                ModelRow(name: Text(verbatim: u.lastPathComponent), isTested: false, isCurrent: true, detail: detail(bytes: ModelTuning.bytes(u.path) ?? 0, inMemory: library.currentInMemory)) { EmptyView() }
            }
            ForEach(installed, id: \.self) { v in
                let isCurrent = library.isCurrent(v.file)
                ModelRow(name: Text(verbatim: v.fullName), isTested: v.isTested, isCurrent: isCurrent, detail: detail(bytes: v.file.bytes, inMemory: v.inMemory)) {
                    if !isCurrent {
                        Button("Use This") { model.use(v) }
                        if library.isOwn { Button("Delete…") { deletes = v } }
                    }
                }
            }
            if installed.isEmpty, library.current == nil { Text("No model yet").foregroundStyle(.secondary) }
            HStack {
                if !library.isOwn { Note("In a ds4 folder of your own the app adds models, and deletes none.") }
                Spacer()
                Button("Add a Model…") { model.addsModel = true }
            }
        } header: { Text("Models on this Mac") }
        if !started.isEmpty {
            Section("Arriving") { ForEach(started, id: \.self) { arriving($0, library) } }
        }
        Section {
            Picker(selection: $model.diskReading) {
                Text("Automatic").tag(DiskReading.automatic)
                Text("Always").tag(DiskReading.always)
                Text("Never").tag(DiskReading.never)
            } label: {
                Text("Read the model from the disk")
                Text("For models larger than the memory: part of the model stays on the disk, and replies are slower. Automatic does it only when it is needed.")
            }
        }
        .sheet(isPresented: $model.addsModel) { AddModel() }
        .confirmationDialog("Delete “\(deletes?.fullName ?? "")”?", isPresented: Binding { deletes != nil } set: { if !$0 { deletes = nil } }, presenting: deletes) { v in
            Button("Delete", role: .destructive) { model.delete(v); looks += 1 }
        } message: { v in Text("It frees up to \(v.size) GB. To use this model again you will have to download it again.") }
    }

    private func detail(bytes: Int, inMemory: Int) -> LocalizedStringResource {
        func gb(_ n: Int) -> Int { (n + SetupStatus.gib - 1) / SetupStatus.gib }
        return if model.diskReading.isOn(bytes: inMemory, memory: model.setupStatus.memory) { "\(gb(bytes)) GB, read from the disk" }
        else if gb(inMemory) < gb(bytes) { "\(gb(bytes)) GB, of which \(gb(inMemory)) in memory" }
        else { "\(gb(bytes)) GB, all in memory" }
    }

    private func arriving(_ v: ModelVersion, _ library: ModelLibrary) -> some View {
        let d = model.downloader, isThis = d.file == v.file, isActive = isThis && d.isBusy
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(verbatim: v.fullName)
                Spacer()
                if isActive { Button("Pause") { Task { await d.stop() } } }
                else {
                    Button("Continue") { d.start(v.file, in: library.folder) }.disabled(d.isBusy)
                    if library.isOwn { Button("Delete…") { deletes = v } }
                }
            }
            if isActive, d.state == .checking { Note("Checking that the file is intact…") }
            else if isActive { DownloadProgress() }
            else { Note("\(ModelDownloader.partial(v.file, in: library.folder) / SetupStatus.gib) of \(v.size) GB are already here.") }
            if isThis, case .failed(let why) = d.state { Label(why, jelly: .warning).font(.callout) }
        }
    }
}

/// A model with its marks: whether it was tried, and whether it is the one that answers.
private struct ModelRow<Actions: View>: View {
    let name: Text, isTested: Bool, isCurrent: Bool, detail: LocalizedStringResource
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    name.lineLimit(1).truncationMode(.middle)
                    if isCurrent { ModelMark("In use", .blue) }
                    TestedMark(isTested: isTested)
                }
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            actions
        }
    }
}

private struct ModelMark: View {
    let text: LocalizedStringResource, color: Color
    init(_ text: LocalizedStringResource, _ color: Color) { self.text = text; self.color = color }
    var body: some View {
        Text(text).font(.caption).fixedSize().padding(.horizontal, 7).padding(.vertical, 2).background(color.opacity(0.16), in: .capsule)
    }
}

struct TestedMark: View {
    let isTested: Bool
    var body: some View {
        if isTested { ModelMark("Tested", .green) }
        else { ModelMark("Not tested yet", .orange).help("Nobody has tried Dwarfshell with this model yet. Tell us how it goes.") }
    }
}

/// The models that can still be downloaded, with what each asks of this Mac.
private struct AddModel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let library = model.library, s = model.setupStatus, d = model.downloader
        let missing = ModelVersion.allCases.filter { !library.isInstalled($0.file) }
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a model").font(.title2.bold())
            Note("This Mac has \(s.memory / SetupStatus.gib) GB of memory and \(s.freeDisk / SetupStatus.gib) GB of free disk.")
            if missing.isEmpty { Note("All the models that the app knows are already here.") }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(missing, id: \.self) { v in
                        let part = ModelDownloader.partial(v.file, in: library.folder)
                        Divider()
                        HStack(alignment: .top, spacing: 10) {
                            ModelOffer(version: v)
                            Spacer(minLength: 8)
                            if d.isBusy, d.file == v.file { Text("Arriving").foregroundStyle(.secondary) }
                            else { Button(part > 0 ? "Continue" : "Download") { d.start(v.file, in: library.folder); dismiss() }.disabled(d.isBusy || v.lacksDisk(s, part) > 0) }
                        }
                    }
                }
                .padding(.trailing, 12)
            }
            .frame(height: 420)
            if d.isBusy { Note("One download at a time: this one can start when the other ends or is paused.") }
            HStack { Spacer(); Button("Close") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20).frame(width: 560)
    }
}

/// A model to download: its marks, and what it asks of this Mac.
struct ModelOffer: View {
    @Environment(AppModel.self) private var model
    let version: ModelVersion

    var body: some View {
        let v = version, s = model.setupStatus, memory = s.memory / SetupStatus.gib
        let lacks = v.lacksDisk(s, ModelDownloader.partial(v.file, in: model.modelFolder))
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(verbatim: v.fullName).fontWeight(.medium)
                if v == .suggested(memory: s.memory) { ModelMark("Suggested", .blue) }
                TestedMark(isTested: v.isTested)
            }
            if lacks > 0 { Note("\(v.size) GB. The disk is too full: free \(lacks / SetupStatus.gib + 1) GB more.") }
            else if DiskReading.isNeeded(bytes: v.inMemory, memory: s.memory) { Note("\(v.size) GB. Too large for the memory: it is read from the disk, and is slower.") }
            else { Note("\(v.size) GB. It fits in the memory.") }
            if let suits = v.suitsMemory, memory < suits, DiskReading.isNeeded(bytes: v.inMemory, memory: s.memory) { Note("The guide of ds4 names it for Macs with \(suits) GB of memory: here it may not start.") }
            Link("License", destination: v.license).font(.callout)
        }
    }
}

extension ModelVersion {
    /// Where who made the model says what may be done with it.
    var license: URL {
        let page = switch self {
        case .small, .balanced, .best: "mistralai/NemoChonk-Nano-95B-A7B-Preview/blob/main/LICENSE.md"
        case .mistralFlash: "mistralai/NemoChonk-Flash-422B-A24B-Preview/blob/main/LICENSE.md"
        case .qwen4: "Qwen/Qwen4-35B-A3B/blob/main/LICENSE"
        case .deepseek4: "deepseek-ai/DeepSeek-V4-Flash/blob/main/LICENSE"
        case .deepseek41: "deepseek-ai/DeepSeek-V4.1-Flash/blob/main/LICENSE"
        case .glm: "zai-org/GLM-5.3-Flash/blob/main/LICENSE"
        }
        return URL(string: "https://huggingface.co/\(page)")!
    }

    var fullName: String {
        switch self {
        case .small: "Mistral 5 Nano, " + String(localized: "Small").lowercased()
        case .balanced: "Mistral 5 Nano, " + String(localized: "Balanced").lowercased()
        case .best: "Mistral 5 Nano, " + String(localized: "Best").lowercased()
        case .qwen4: "Qwen4 35B"
        case .deepseek4: "DeepSeek V4 Flash"
        case .glm: "GLM 5.3 Flash"
        case .mistralFlash: "Mistral 5 Flash"
        case .deepseek41: "DeepSeek V4.1 Flash"
        }
    }

    /// Bytes missing on the disk for the rest of the file. Zero or less when there is room.
    func lacksDisk(_ s: SetupStatus, _ part: Int) -> Int { file.bytes - part + SetupStatus.gib - s.freeDisk }
}
