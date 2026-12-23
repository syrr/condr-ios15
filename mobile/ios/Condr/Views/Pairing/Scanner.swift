import AVFoundation
import SwiftUI

/// The camera finding the Invite's QR code (ADR 0040). Upstream uses VisionKit's
/// DataScanner (iOS 16); the iOS 15 fallback drives AVFoundation's metadata output
/// directly, which is all a QR-only scan needs.
struct CodeScanner: UIViewControllerRepresentable {
    let found: (String) -> Void

    /// Whether this device can scan at all; the simulator cannot.
    static var available: Bool {
        AVCaptureDevice.default(for: .video) != nil
    }

    /// Whether a scanned code is an Invite link worth trying.
    static func isInvite(_ text: String) -> Bool {
        text.hasPrefix("p2p://") || text.hasPrefix("tcp://")
    }

    func makeUIViewController(context: Context) -> ScannerViewController {
        let scanner = ScannerViewController()
        scanner.found = found
        return scanner
    }

    func updateUIViewController(_ scanner: ScannerViewController, context: Context) {}

    static func dismantleUIViewController(
        _ scanner: ScannerViewController, coordinator: Coordinator
    ) {
        scanner.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator {}
}

final class ScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var found: ((String) -> Void)?
    private let session = AVCaptureSession()
    private var preview: AVCaptureVideoPreviewLayer?
    private var done = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        guard let device = AVCaptureDevice.default(for: .video),
            let input = try? AVCaptureDeviceInput(device: device),
            session.canAddInput(input)
        else { return }
        session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard session.canAddOutput(output) else { return }
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(preview)
        self.preview = preview
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        start()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stop()
    }

    private func start() {
        guard !session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.startRunning()
        }
    }

    func stop() {
        guard session.isRunning else { return }
        DispatchQueue.global(qos: .userInitiated).async { [session] in
            session.stopRunning()
        }
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !done else { return }
        for case let code as AVMetadataMachineReadableCodeObject in metadataObjects {
            guard let link = code.stringValue, CodeScanner.isInvite(link) else { continue }
            done = true
            stop()
            found?(link)
            return
        }
    }
}
