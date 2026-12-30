import AVFoundation
import DS4Link
import LocalAuthentication
import SwiftUI

/// Before the pairing.
struct WelcomeView: View {
    @Environment(Phone.self) private var phone
    @State private var scans = false
    @State private var pairing = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Image(systemName: "laptopcomputer.and.iphone").font(.system(size: 64)).foregroundStyle(.accent).accessibilityHidden(true)
            Text("Dwarfshell from your iPhone").font(.title.bold()).multilineTextAlignment(.center)
            Text("On the Mac, open the settings of Dwarfshell, choose “iPhone” and then “Pair an iPhone…”. Be on the same Wi-Fi network.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            if let problem { Text(verbatim: problem).multilineTextAlignment(.center).foregroundStyle(.waiting) }
            Spacer()
            if pairing { ProgressView("Pairing…") } else {
                Button { problem = nil; scans = true } label: { Text("Frame the Code").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                Button("Try Without a Mac") { phone.startDemo() }.controlSize(.large)
            }
            Text("The two devices talk directly, without a server. You do not need an account.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .sheet(isPresented: $scans) {
            ScannerSheet { code in scans = false; Task { await pair(code) } }
        }
    }

    private func pair(_ code: PairingCode) async {
        pairing = true
        defer { pairing = false }
        do { try await phone.pair(code) } catch {
            problem = switch (error as? LinkError)?.why {
            case "expired": String(localized: "This code has expired. Show a new one on the Mac.")
            case "version": String(localized: "The Mac and the iPhone have different versions of Dwarfshell. Update both.")
            case "unreachable": String(localized: "The Mac cannot be reached. Check that both are on the same Wi-Fi network, and that Dwarfshell may use the local network in the settings of the iPhone.")
            case .some: String(localized: "The Mac did not accept the code. Show a new one.")
            case nil: (error as? LAError)?.code == .passcodeNotSet ? String(localized: "Set a passcode on this iPhone first: it protects what you allow.") : error.localizedDescription
            }
        }
    }
}

struct ScannerSheet: View {
    let found: (PairingCode) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var allowed: Bool?
    @State private var isOther = false
    @State private var text = ""

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                #if targetEnvironment(simulator)
                TextField(text: $text) { Text(verbatim: "Code") }.textFieldStyle(.roundedBorder).padding().onSubmit { check(text) }
                    // From the command line: simctl launch … -code "dwarfshell1:…"
                    .task { if let c = UserDefaults.standard.string(forKey: "code") { check(c) } }
                #else
                if allowed == true { CameraView(found: check).ignoresSafeArea(edges: .bottom) }
                else if allowed == false {
                    ContentUnavailableView {
                        Label("The camera is off", systemImage: "camera")
                    } description: { Text("Dwarfshell needs it to read the code.") } actions: {
                        Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    }
                }
                #endif
                if isOther { Text("This is not a Dwarfshell code").padding(12).background(.regularMaterial, in: .capsule).padding(.bottom, 32) }
            }
            .navigationTitle("Frame the Code").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task { allowed = await AVCaptureDevice.requestAccess(for: .video) }
        }
    }

    private func check(_ s: String) {
        if let c = PairingCode(text: s) { found(c) } else { isOther = true }
    }
}

private struct CameraView: UIViewRepresentable {
    let found: (String) -> Void

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    @MainActor final class Reader: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        nonisolated(unsafe) let session = AVCaptureSession()
        let queue = DispatchQueue(label: "camera")
        var found: ((String) -> Void)?
        var last: String?

        nonisolated func metadataOutput(_: AVCaptureMetadataOutput, didOutput all: [AVMetadataObject], from _: AVCaptureConnection) {
            guard let s = (all.first as? AVMetadataMachineReadableCodeObject)?.stringValue else { return }
            MainActor.assumeIsolated { if s != last { last = s; found?(s) } }
        }
    }

    func makeCoordinator() -> Reader { Reader() }

    func makeUIView(context: Context) -> Preview {
        let v = Preview(), r = context.coordinator, out = AVCaptureMetadataOutput()
        r.found = found
        if let d = AVCaptureDevice.default(for: .video), let i = try? AVCaptureDeviceInput(device: d), r.session.canAddInput(i), r.session.canAddOutput(out) {
            r.session.addInput(i); r.session.addOutput(out)
            out.setMetadataObjectsDelegate(r, queue: .main)
            out.metadataObjectTypes = [.qr]
        }
        v.preview.session = r.session
        v.preview.videoGravity = .resizeAspectFill
        r.queue.async { r.session.startRunning() }
        return v
    }

    func updateUIView(_: Preview, context: Context) { context.coordinator.found = found }
    static func dismantleUIView(_: Preview, coordinator r: Reader) { r.queue.async { r.session.stopRunning() } }
}
