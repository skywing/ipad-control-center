import AppKit

let home = FileManager.default.homeDirectoryForCurrentUser.path
func run(_ path: String, _ args: [String] = [], timeout: Double = 6) throws -> Data {
  let p = Process()
  let out = Pipe()
  p.executableURL = URL(fileURLWithPath: path)
  p.arguments = args
  var env = ProcessInfo.processInfo.environment
  env["PATH"] =
    home + "/.local/bin:" + home
    + "/.npm-global/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
  p.environment = env
  p.standardOutput = out
  p.standardError = FileHandle.nullDevice
  p.standardInput = FileHandle.nullDevice
  try p.run()
  DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
  let data = out.fileHandleForReading.readDataToEndOfFile()
  p.waitUntilExit()
  guard p.terminationStatus == 0 else {
    throw Problem("Command failed. Check the app, target and Mac permissions.")
  }
  return data
}
func object(_ data: Data) throws -> Object {
  guard let value = try JSONSerialization.jsonObject(with: data) as? Object else {
    throw Problem("Unexpected server response.")
  }
  return value
}
struct Herdr {
  static let cli = home + "/.local/bin/herdr-app"
  static func read() throws -> Workspace {
    try Workspace(object(run(cli, ["ls"])), object(run(cli, ["status"])))
  }
  static func zoom(_ session: Session, in workspace: Workspace, expand: Bool) throws -> String {
    let file = URL(fileURLWithPath: home + "/.config/herdr-app/view.json")
    func zoomed() throws -> Bool {
      try workspace.paneIsZoomed(session, view: object(Data(contentsOf: file)))
    }
    if try zoomed() == expand {
      return expand ? "Pane already expanded" : "Layout already restored"
    }
    try perform("pane.zoom", ["pane": session.pane])
    // Wait for Herdr to persist the toggle before accepting another zoom tap.
    for _ in 0..<12 {
      if (try? zoomed()) == expand { return expand ? "Pane expanded" : "Layout restored" }
      Thread.sleep(forTimeInterval: 0.05)
    }
    return "Check the pane layout on your Mac."
  }

  static func perform(_ name: String, _ args: Object = [:]) throws {
    var input = ["do", name]
    if !args.isEmpty {
      input.append(
        String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self))
    }
    _ = try run(cli, input)
  }
}

// Accessed only from the companion's serial command queue.
final class Actions {
  private var restore: (AXUIElement, CGPoint, CGSize)?
  private var servers: [String: Process] = [:]
  func shutdown() { for process in servers.values where process.isRunning { process.interrupt() } }
  func execute(_ request: Request, customServer: OMLXEndpoint?) throws -> String {
    let a = request.action
    let workspace = (a.requiresTarget || a == .focus) ? try Herdr.read() : nil
    let target = try workspace?.validate(request)
    let folder = workspace?.folder
    func split(_ argv: [String], _ direction: String = "down") throws {
      guard let target else { throw Problem("No active pane") }
      try Herdr.perform("pane.split", ["direction": direction, "pane": target.pane, "argv": argv])
    }
    func command(_ args: [String]) throws {
      try split(
        [
          "/bin/sh", "-c", "\"$@\"; printf '\\nExit %s · Return to close' \"$?\"; read -r line",
          "icc",
        ] + args)
    }
    switch a {
    case .focus:
      guard let target else { throw Problem("Session ended") }
      try Herdr.perform("agent.focus", ["terminal": target.id])
      try openApp("Herdr")
      return target.location
    case .sidebar: try Herdr.perform("layout.toggle", ["id": "sidebar"])
    case .splitRight, .splitDown:
      try Herdr.perform("pane.split", ["direction": a == .splitRight ? "right" : "down"])
    case .zoomIn, .zoomOut:
      guard let target, let workspace else { throw Problem("Select a pane first.") }
      return try Herdr.zoom(target, in: workspace, expand: a == .zoomIn)
    case .goTo:
      try Herdr.perform("mod.open", ["name": "picker"])
      try openApp("Herdr")
    case .closeTab:
      let args = try Herdr.read().closeArguments(for: request)
      try Herdr.perform("tab.close", args)
    case .shell: try split(["/bin/zsh", "-l"], "right")
    case .tab: try Herdr.perform("tab.new")
    case .claude, .codex: try Herdr.perform("tab.new", ["argv": [a.rawValue]])
    case .prompt:
      guard let target, let text = request.message else { throw Problem("Missing prompt") }
      _ = try run(home + "/.local/bin/hc", ["send", "--if", "idle", "--", target.id, text])
      return "Prompt submitted to " + target.app
    case .tests: try command(["npm", "test"])
    case .status: try command(["git", "status"])
    case .diff: try command(["git", "diff"])
    case .reviewChanges: try command(["/bin/sh", "-c", "git --no-pager diff && npm test"])
    case .code: try openApp("Visual Studio Code")
    case .terminal: try openApp("Terminal")
    case .herdr: try openApp("Herdr")
    case .safari: try openApp("Safari")
    case .screenshot:
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
      p.arguments = ["-i", "-c"]
      try p.run()
      return "Select an area on the Mac to copy"
    case .mute, .louder, .quieter:
      let change = a == .louder ? "+ 6" : "- 6"
      let script =
        a == .mute
        ? "set volume output muted (not (output muted of (get volume settings)))"
        : "set v to (output volume of (get volume settings)) " + change
          + "\nif v < 0 then set v to 0\nif v > 100 then set v to 100\nset volume output volume v"
      _ = try run("/usr/bin/osascript", ["-e", script])
    case .left, .right, .maximize, .restore: try window(a)
    case .focusMode: _ = try run("/usr/bin/shortcuts", ["run", "Control Center Focus"])
    case .dashboard:
      let server = try customServer ?? OMLXEndpoint.local()
      _ = try run("/usr/bin/open", [server.dashboard.absoluteString])
    case .dev, .startCoding, .docs, .endSession:
      guard let folder, folder.hasPrefix("/") else {
        throw Problem("Choose a local project space first.")
      }
      let url = URL(fileURLWithPath: folder)
      if a == .docs {
        _ = try run("/usr/bin/open", [url.appendingPathComponent("README.md").path])
        return "Opened project README"
      }
      if a == .endSession {
        try command(["git", "status"])
        guard let p = servers[folder], p.isRunning else {
          return "Git status opened. No managed server."
        }
        p.interrupt()
        return "Stop requested for this project's server"
      }
      if a == .startCoding { _ = try run("/usr/bin/open", ["-a", "Visual Studio Code", folder]) }
      if servers[folder]?.isRunning != true {
        guard
          FileManager.default.fileExists(atPath: url.appendingPathComponent("package.json").path)
        else { throw Problem("No package.json in this space.") }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        p.arguments = ["npm", "run", "dev"]
        p.currentDirectoryURL = url
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:" + home + "/.local/bin:/usr/bin:/bin"
        p.environment = env
        let log = FileManager.default.temporaryDirectory.appendingPathComponent(
          "icc-" + UUID().uuidString + ".log")
        guard
          FileManager.default.createFile(
            atPath: log.path, contents: nil, attributes: [.posixPermissions: 0o600])
        else { throw Problem("Cannot create server log.") }
        let handle = try FileHandle(forWritingTo: log)
        p.standardOutput = handle
        p.standardError = handle
        p.standardInput = FileHandle.nullDevice
        try p.run()
        servers[folder] = p
        Thread.sleep(forTimeInterval: 0.65)
        guard p.isRunning else {
          _ = try? run("/usr/bin/open", ["-t", log.path])
          throw Problem("Dev server exited. Check the log on the Mac.")
        }
      }
      if a == .startCoding { _ = try run("/usr/bin/open", ["http://localhost:3000"]) }
      return "npm run dev is running"
    case .refresh: break
    }
    return "Done"
  }
  private func openApp(_ app: String) throws { _ = try run("/usr/bin/open", ["-a", app]) }
  private func window(_ a: Action) throws {
    guard AXIsProcessTrusted() else {
      throw Problem("Allow Companion in Mac Accessibility settings.")
    }
    let failure = Problem("Cannot arrange this window.")
    var element: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(
        AXUIElementCreateSystemWide(), kAXFocusedWindowAttribute as CFString, &element) == .success,
      let element
    else { throw failure }
    let win = element as! AXUIElement
    var pos = CGPoint.zero
    var size = CGSize.zero
    if a == .restore {
      guard let prior = restore, CFEqual(win, prior.0) else {
        throw Problem("Select the last arranged window.")
      }
      pos = prior.1
      size = prior.2
    } else {
      var point: CFTypeRef?
      var dimensions: CFTypeRef?
      guard
        AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &point) == .success,
        let point,
        AXUIElementCopyAttributeValue(win, kAXSizeAttribute as CFString, &dimensions) == .success,
        let dimensions,
        AXValueGetValue(point as! AXValue, .cgPoint, &pos),
        AXValueGetValue(dimensions as! AXValue, .cgSize, &size)
      else { throw failure }
      restore = (win, pos, size)
      let frame = DispatchQueue.main.sync { () -> CGRect in
        let h = NSScreen.screens.first?.frame.height ?? 0
        let f =
          NSScreen.screens.first(where: {
            $0.frame.contains(CGPoint(x: pos.x + size.width / 2, y: h - pos.y - size.height / 2))
          })?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        return CGRect(x: f.minX, y: h - f.maxY, width: f.width, height: f.height)
      }
      guard frame.width > 0 else { throw failure }
      pos = frame.origin
      size = frame.size
      if a != .maximize { size.width /= 2 }
      if a == .right { pos.x += size.width }
    }
    guard
      AXUIElementSetAttributeValue(
        win, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!) == .success,
      AXUIElementSetAttributeValue(
        win, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &pos)!) == .success
    else { throw failure }
  }
}
