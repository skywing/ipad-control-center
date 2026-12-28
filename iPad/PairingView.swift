import AVFoundation
import SwiftUI

struct PairingView: View {
  @EnvironmentObject var client: Client
  @AppStorage("stayAwake") var stayAwake = true
  @State private var scanning = false
  @State private var error = ""
  @State private var forget: SavedMac?
  @State private var rename: SavedMac?
  @State private var nickname = ""
  @State private var scanned: Pairing?

  private func row(_ mac: SavedMac) -> some View {
    let selected = !client.demo && client.macs.selectedID == mac.id
    let label = client.macs.label(for: mac)
    return HStack(spacing: 16) {
      Button {
        client.selectMac(mac.id)
      } label: {
        HStack(spacing: 14) {
          Image(systemName: "desktopcomputer").font(.title2)
          VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.headline).lineLimit(1)
            if !mac.nickname.isEmpty && !mac.host.isEmpty {
              Text(mac.host).font(.caption).foregroundStyle(.secondary)
            }
          }
          Spacer()
          if selected {
            Label(client.online ? "Connected" : "Connecting", systemImage: "checkmark.circle.fill")
              .font(.subheadline).foregroundColor(client.online ? .lime : .orange)
          } else {
            Text("Connect").font(.subheadline).foregroundColor(.lime)
          }
        }.frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("select-" + label)
      Menu {
        Button("Rename") {
          nickname = mac.nickname
          rename = mac
        }
        Button("Forget Mac", role: .destructive) { forget = mac }
      } label: {
        Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
      }.buttonStyle(.borderless).accessibilityLabel("Manage " + label)
    }
  }
  var body: some View {
    NavigationStack {
      Form {
        if client.demo { Button("Exit demo") { client.exitDemo() } }
        if !client.macs.entries.isEmpty {
          Section {
            ForEach(client.macs.entries) { mac in row(mac) }
          } header: {
            Text("Saved Macs")
          } footer: {
            Text("Tap a Mac to switch control. Only one Mac is active at a time.")
          }
        }
        Section("Pair a Mac") {
          Text(
            "On the same Wi-Fi network, open Companion in the Mac menu bar and expand Pair iPad. Scan only your own Mac’s code."
          )
          Button(
            client.macs.entries.isEmpty ? "Scan pairing code" : "Add Mac",
            systemImageCompat: "qrcode.viewfinder"
          ) {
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
        .alert(
          "Rename Mac",
          isPresented: Binding(get: { rename != nil }, set: { if !$0 { rename = nil } }),
          presenting: rename
        ) { mac in
          TextField("Nickname", text: $nickname)
          Button("Cancel", role: .cancel) {}
          Button("Save") { client.renameMac(mac.id, to: nickname) }
        } message: { _ in
          Text("Leave blank to use the Mac’s own name.")
        }
        .alert(
          "Forget this Mac?",
          isPresented: Binding(get: { forget != nil }, set: { if !$0 { forget = nil } }),
          presenting: forget
        ) { mac in
          Button("Cancel", role: .cancel) {}
          Button("Forget Mac", role: .destructive) { client.forgetMac(mac.id) }
        } message: { mac in
          Text("To reconnect to " + client.macs.label(for: mac) + ", scan its pairing code again.")
        }
        .sheet(
          isPresented: $scanning,
          onDismiss: {
            if let scanned {
              self.scanned = nil
              client.addMac(scanned)
            }
          }
        ) {
          ZStack(alignment: .topTrailing) {
            Scanner { p in
              guard scanning else { return }
              scanned = p
              scanning = false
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
