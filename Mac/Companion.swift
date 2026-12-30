import CoreImage.CIFilterBuiltins
import Network
import ServiceManagement
import SwiftUI

final class Server: ObservableObject {
  @Published var pairing: Pairing?
  @Published var status = "Starting"
  @Published var connected = false
  @Published var last = "No actions yet"
  @Published private(set) var customServer: OMLXEndpoint?
  private let serverAccount = "omlx-server-v1"
  private var listener: NWListener?
  private var candidates: [UUID: Link] = [:]
  private var active: Link?
  private var page = Page.control
  private var state = Snapshot()
  private let commands = DispatchQueue(label: "icc.commands")
  let sharing = UsageSharing()
  private let actions = Actions()
  private var reading = false, scanning = false, polling = false, busy = false
  private var nextScan = Date.distantPast, nextLocal = Date.distantPast
  private var timer: Timer?
  init() {
    do {
      if let saved = try Vault.read() {
        pairing = saved
      } else {
        let p = Pairing()
        try Vault.save(p)
        pairing = p
      }
      listen()
    } catch { status = "Keychain unavailable. Restart Companion." }
    do {
      if let data = try Vault.readData(account: serverAccount) {
        customServer = try JSONDecoder().decode(OMLXEndpoint.self, from: data)
      }
    } catch { last = "Could not read the custom oMLX server. Using this Mac." }
    sharing.changed = { [weak self] in
      guard let self else { return }
      self.state.sharedUsage = nil
      self.scanning = false
      self.nextScan = .distantPast
      self.tick()
    }
    timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick()
    }
  }
  func setServer(_ endpoint: OMLXEndpoint?, reading: LocalAI? = nil) throws {
    try Vault.saveData(endpoint.map { try JSONEncoder().encode($0) }, account: serverAccount)
    customServer = endpoint
    state.local = reading ?? LocalAI()
    nextLocal = .distantPast
    tick()
  }
  func reset() {
    do {
      let p = Pairing()
      try Vault.save(p)
      pairing = p
      listener?.cancel()
      for link in Array(candidates.values) { link.stop() }
      active?.stop()
      listen()
    } catch { last = "Could not change pairing key" }
  }
  func listen() {
    guard let pairing else { return }
    do {
      let l = try NWListener(using: pairing.parameters)
      listener = l
      l.service = NWListener.Service(name: pairing.name, type: Pairing.service)
      l.stateUpdateHandler = { [weak self, weak l] state in
        guard let self, self.listener === l else { return }
        switch state {
        case .ready: self.status = "Ready to pair"
        case .failed(let error), .waiting(let error): self.status = error.localizedDescription
        default: break
        }
      }
      l.newConnectionHandler = { [weak self, weak l] conn in
        guard let self, self.listener === l, self.candidates.count < 6 else {
          conn.cancel()
          return
        }
        let link = Link(conn)
        let id = UUID()
        self.candidates[id] = link
        link.ended = { [weak self, weak link] in
          self?.candidates[id] = nil
          if self?.active === link {
            self?.active = nil
            self?.connected = false
          }
        }
        link.received = { [weak self, weak link] packet in
          guard let self, let link else { return }
          if let page = packet.page {
            if self.active !== link {
              self.active?.stop()
              self.active = link
              self.connected = true
            }
            self.page = page
            self.tick()
          }
          if self.active === link, let r = packet.request { self.execute(r, link) }
        }
        link.start()
      }
      l.start(queue: .main)
    } catch { status = error.localizedDescription }
  }
  private func execute(_ request: Request, _ link: Link) {
    if request.action == .refresh {
      nextScan = .distantPast
      nextLocal = .distantPast
      tick()
      link.send(Packet(feedback: "Refreshing…"))
      return
    }
    guard !busy else {
      link.send(Packet(feedback: "Another action is in progress."))
      return
    }
    busy = true
    let endpoint = customServer
    commands.async { [self] in
      let message: String
      do {
        message = try actions.execute(request, customServer: endpoint) {
          // Link.stop() clears active synchronously on the main queue.
          guard DispatchQueue.main.sync(execute: { self.active === link }) else {
            throw Problem("Connection closed.")
          }
        }
      } catch {
        message =
          (error as? Problem)?.detail ?? "Action failed. Check the app or permissions on your Mac."
      }
      DispatchQueue.main.async { [self] in
        busy = false
        guard active === link else { return }
        last = message
        link.send(Packet(feedback: message))
        tick()
      }
    }
  }
  private func tick() {
    guard let active else { return }
    active.send(Packet(state: state))
    if !reading {
      reading = true
      commands.async { [self] in
        let workspace = try? Herdr.read()
        DispatchQueue.main.async { [self] in
          reading = false
          state.sessions = workspace?.sessions ?? []
          state.current = workspace?.current
          state.activeTab = workspace?.activeTab
          state.projectFolder = workspace?.projectFolder
          state.herdr = workspace != nil
          self.active?.send(Packet(state: state))
        }
      }
    }
    if page == .monitor, !scanning, nextScan < Date() {
      scanning = true
      sharing.refresh { [weak self] usage, shared, finished in
        guard let self else { return }
        self.state.usage = usage
        if finished || self.state.sharedUsage == nil {
          self.state.sharedUsage = shared
        }
        if finished {
          self.scanning = false
          self.nextScan = Date().addingTimeInterval(60)
        }
        self.active?.send(Packet(state: self.state))
      }
    }
    if page == .local, !polling, nextLocal < Date() {
      polling = true
      let selected = customServer
      Task { @MainActor [self] in
        defer { polling = false }
        let reading: LocalAI
        if let endpoint = selected ?? (try? OMLXEndpoint.local()) {
          do {
            reading = try await endpoint.read()
          } catch {
            reading = LocalAI(
              state: error is Problem ? "Check access" : "Offline", serverName: endpoint.serverName)
          }
        } else {
          reading = LocalAI(state: "Not configured")
        }
        // A save can happen while the old endpoint is still answering.
        guard customServer == selected else { return }
        state.local = reading
        nextLocal = Date().addingTimeInterval(4)
        self.active?.send(Packet(state: state))
      }
    }
  }
  func quit() {
    active?.stop()
    listener?.cancel()
    commands.async { [self] in
      actions.shutdown()
      DispatchQueue.main.async { NSApp.terminate(nil) }
    }
  }
}
@main struct Companion: App {
  @StateObject var server = Server()
  var body: some Scene {
    MenuBarExtra(
      "Control Center Companion",
      systemImage: server.connected ? "checkmark.circle.fill" : "ipad.landscape"
    ) {
      CompanionPanel(server: server)
    }.menuBarExtraStyle(.window)
    Window("oMLX server", id: "omlx-server") {
      OMLXSettings(server: server)
    }.defaultSize(width: 580, height: 610)
    Window("Usage sharing", id: "usage-sharing") {
      UsageSettings(sharing: server.sharing)
    }.defaultSize(width: 590, height: 640)
  }
}
struct CompanionPanel: View {
  @ObservedObject var server: Server
  @Environment(\.openWindow) private var openWindow
  @State private var reveal = false
  @State private var confirm = false
  @State private var login = SMAppService.mainApp.status == .enabled
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Label("Control Center Companion", systemImage: "ipad.landscape").font(.headline)
      Label(server.connected ? "iPad connected" : server.status, systemImage: "circle.fill")
        .foregroundStyle(server.connected ? Color.green : .secondary)
      if let p = server.pairing {
        DisclosureGroup("Pair iPad", isExpanded: $reveal) {
          VStack {
            if let image = qr(p.code) {
              Image(nsImage: image).interpolation(.none).resizable().frame(width: 220, height: 220)
                .padding(16).background(.white)
            }
            Text(
              "Scan in the iPad app on the same network. Keep this code private. It grants control of your Mac."
            ).font(.callout)
          }.padding(.top, 10)
        }
      }
      Divider()
      Button("Usage sharing…") {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "usage-sharing")
      }
      Button("oMLX server…") {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "omlx-server")
      }
      Text(server.last).font(.callout).foregroundStyle(.secondary)
      Toggle("Launch at login", isOn: $login).onChange(of: login) { value in
        do {
          if value {
            try SMAppService.mainApp.register()
          } else {
            try SMAppService.mainApp.unregister()
          }
        } catch {
          server.last = "Check Login Items in System Settings."
          login = SMAppService.mainApp.status == .enabled
        }
      }
      Button("Window control permissions") {
        NSWorkspace.shared.open(
          URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        )
      }
      Button("Reset pairing…") { confirm = true }.confirmationDialog(
        "Disconnect all iPads and replace the pairing code?", isPresented: $confirm
      ) { Button("Reset pairing", role: .destructive) { server.reset() } }
      Divider()
      Button("Quit Companion") { server.quit() }.keyboardShortcut("q")
    }.padding(20).frame(width: 326).onDisappear { reveal = false }
  }
  func qr(_ code: String) -> NSImage? {
    let filter = CIFilter.qrCodeGenerator()
    filter.message = Data(code.utf8)
    guard let output = filter.outputImage else { return nil }
    let image = output.transformed(by: CGAffineTransform(scaleX: 6, y: 6))
    guard let cg = CIContext().createCGImage(image, from: image.extent) else { return nil }
    return NSImage(cgImage: cg, size: image.extent.size)
  }
}
