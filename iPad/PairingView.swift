import AVFoundation
import SwiftUI

struct PairingView: View {
  @EnvironmentObject var client: Client
  @AppStorage("stayAwake") var stayAwake = true
  @State private var scanning = false
  @State private var error = ""
  @State private var forget = false
  var body: some View {
    NavigationStack {
      Form {
        Section("Connection") {
          Label(client.status, systemImage: "desktopcomputer")
          if client.demo { Button("Exit demo") { client.exitDemo() } }
          if client.paired {
            Button("Forget Mac", role: .destructive) { forget = true }
              .confirmationDialog("Remove pairing from this iPad?", isPresented: $forget) {
                Button("Forget Mac", role: .destructive) { client.changePair(nil) }
              }
          } else {
            Text(
              "On the same Wi-Fi network, open Companion in the Mac menu bar and expand Pair iPad. Scan only your own Mac’s code."
            )
            Button("Scan pairing code", systemImageCompat: "qrcode.viewfinder") {
              AVCaptureDevice.requestAccess(for: .video) { ok in
                DispatchQueue.main.async {
                  if ok && AVCaptureDevice.default(for: .video) != nil {
                    scanning = true
                  } else {
                    error = "Camera unavailable. Allow camera access in Settings on your iPad."
                  }
                }
              }
            }
            if !error.isEmpty { Text(error).foregroundStyle(.orange) }
          }
        }
        Section("Desk") {
          Toggle("Stay awake while charging", isOn: $stayAwake)
          Text("Swipe left or right to change pages. Tap the connection status to return here.")
          if !client.demo { Button("Explore with sample data") { client.showDemo() } }
        }
        if !client.toast.isEmpty { Text(client.toast) }
      }.navigationTitle("Control Center")
        .toolbar {
          ToolbarItem(placement: .confirmationAction) { Button("Done") { client.settings = false } }
        }
        .sheet(isPresented: $scanning) {
          ZStack(alignment: .topTrailing) {
            Scanner { p in
              scanning = false
              client.changePair(p)
            }
            Button("Cancel") { scanning = false }.buttonStyle(.borderedProminent).padding()
          }
        }
    }
  }
}
extension Button where Label == SwiftUI.Label<Text, Image> {
  init(_ title: String, systemImageCompat icon: String, action: @escaping () -> Void) {
    self.init(action: action) { SwiftUI.Label(title, systemImage: icon) }
  }
}
struct Scanner: UIViewControllerRepresentable {
  var found: (Pairing) -> Void
  func makeUIViewController(context: Context) -> Camera {
    let camera = Camera()
    camera.found = found
    return camera
  }
  func updateUIViewController(_ uiViewController: Camera, context: Context) {}
  final class Camera: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    let session = AVCaptureSession()
    let queue = DispatchQueue(label: "pair.camera")
    var found: ((Pairing) -> Void)?
    lazy var preview = AVCaptureVideoPreviewLayer(session: session)
    override func viewDidLoad() {
      super.viewDidLoad()
      let output = AVCaptureMetadataOutput()
      guard
        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
        let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input),
        session.canAddOutput(output)
      else { return }
      session.addInput(input)
      session.addOutput(output)
      output.setMetadataObjectsDelegate(self, queue: .main)
      output.metadataObjectTypes = [.qr]
      preview.videoGravity = .resizeAspectFill
      view.layer.addSublayer(preview)
      queue.async { [session] in session.startRunning() }
    }
    override func viewDidLayoutSubviews() {
      super.viewDidLayoutSubviews()
      preview.frame = view.bounds
      preview.connection?.videoOrientation =
        view.window?.windowScene?.interfaceOrientation == .landscapeLeft
        ? .landscapeLeft : .landscapeRight
    }
    override func viewDidDisappear(_ animated: Bool) {
      super.viewDidDisappear(animated)
      queue.async { [session] in session.stopRunning() }
    }
    func metadataOutput(
      _ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject],
      from connection: AVCaptureConnection
    ) {
      guard let text = (metadataObjects.first as? AVMetadataMachineReadableCodeObject)?.stringValue,
        let p = Pairing.parse(text)
      else { return }
      found?(p)
      found = nil
    }
  }
}
