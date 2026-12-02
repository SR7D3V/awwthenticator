import AuthCore
@preconcurrency import AVFoundation
import SwiftUI
import Vision

// Session work stays on `queue`; published state stays on the main actor.
final class CameraScanner: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum State { case starting, running, denied, noCamera }
    @MainActor @Published var state = State.starting
    @MainActor @Published var cameras: [AVCaptureDevice] = []
    @MainActor @Published var selectedID = ""
    @MainActor var onCode: (String) -> Void = { _ in }

    let session = AVCaptureSession()
    /// The panel can close while macOS is still asking for permission.
    @MainActor private var isStopped = false
    private let queue = DispatchQueue(label: "camera")
    private var lastScan = Date.distantPast // only touched on `queue`

    @MainActor func start() async {
        isStopped = false
        guard await AVCaptureDevice.requestAccess(for: .video) else { state = .denied; return }
        cameras = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video, position: .unspecified).devices
        guard let camera = AVCaptureDevice.default(for: .video) ?? cameras.first else { state = .noCamera; return }
        guard !Task.isCancelled, !isStopped else { return }
        selectedID = camera.uniqueID
        use(camera)
    }

    @MainActor func use(_ camera: AVCaptureDevice) {
        queue.async { [self] in
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            let input = try? AVCaptureDeviceInput(device: camera)
            if let input, session.canAddInput(input) { session.addInput(input) }
            if session.outputs.isEmpty {
                let output = AVCaptureVideoDataOutput()
                output.setSampleBufferDelegate(self, queue: queue)
                if session.canAddOutput(output) { session.addOutput(output) }
            }
            session.commitConfiguration()
            let ready = !session.inputs.isEmpty
            if ready, !session.isRunning { session.startRunning() }
            Task { @MainActor in self.state = ready ? .running : .noCamera }
        }
    }

    @MainActor func stop() {
        isStopped = true
        onCode = { _ in }
        queue.async { [self] in if session.isRunning { session.stopRunning() } }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard Date().timeIntervalSince(lastScan) > 0.15, let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        lastScan = Date()
        let codes = QRCode.detect(VNImageRequestHandler(cvPixelBuffer: pixels))
        guard !codes.isEmpty else { return }
        Task { @MainActor in codes.forEach(self.onCode) }
    }
}

private struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer = layer
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

struct CameraView: View {
    @EnvironmentObject private var model: AppModel
    @StateObject private var scanner = CameraScanner()
    @State private var message = "Center the QR code"
    @State private var seen: Set<String> = []
    @State private var batches: [Int: Set<Int>] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: Grid.group) {
            ZStack {
                Color(hex: 0x352257)
                switch scanner.state {
                case .starting: Text("Starting camera…").foregroundStyle(Color.cream)
                case .running:
                    CameraPreview(session: scanner.session)
                    PixelRect(unit: 6, steps: 1).strokeBorder(Color.gold, lineWidth: 4).frame(width: 190, height: 190).accessibilityHidden(true)
                case .denied:
                    notice("Camera access required", "Allow it in Privacy & Security > Camera.") {
                        Button("Open Settings") { openSettings("Privacy_Camera") }.buttonStyle(PixelButtonStyle(kind: .primary))
                    }
                case .noCamera: notice("No camera found", "Scan your screen or choose an image.") { EmptyView() }
                }
            }
            .frame(maxWidth: .infinity).frame(height: 270)
            .clipShape(PixelRect(unit: 3, steps: 1)).padding(3).background(PixelRect(unit: 3).fill(Color.ink))
            Text(message).fixedSize(horizontal: false, vertical: true)
            if scanner.cameras.count > 1 {
                Button(action: switchCamera) { Text("Switch camera").frame(maxWidth: .infinity) }.buttonStyle(PixelButtonStyle())
            }
        }
        .padding(Grid.gutter)
        .task {
            scanner.onCode = handle
            model.stopCamera = { [weak scanner] in scanner?.stop() }
            await scanner.start()
        }
        .onDisappear { scanner.stop() }
    }

    private func switchCamera() {
        let i = scanner.cameras.firstIndex { $0.uniqueID == scanner.selectedID } ?? 0
        let next = scanner.cameras[(i + 1) % scanner.cameras.count]
        scanner.selectedID = next.uniqueID
        scanner.use(next)
        message = next.localizedName
    }

    private func notice(_ title: String, _ detail: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 10) {
            Text(title).font(.body8).foregroundStyle(Color.cream)
            Text(detail).multilineTextAlignment(.center).foregroundStyle(Color.cream)
            action()
        }
        .padding(20)
    }

    private func handle(_ payload: String) {
        guard model.screen == .camera, seen.insert(payload).inserted else { return }
        do {
            let result = try OTPLink.parse(payload)
            guard let batch = result.batch else { try model.save(result); return }
            let done = batches[batch.id, default: []].union([batch.index])
            let text = try model.save(result, returnToList: done.count >= batch.count)
            batches[batch.id] = done
            message = "Scanned \(done.count) of \(batch.count). Show the next code."
        } catch {
            message = error.localizedDescription
            if !(error is OTPLinkError) { seen.remove(payload) }
        }
    }
}
