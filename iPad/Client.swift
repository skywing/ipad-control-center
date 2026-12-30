import AVFoundation
import Network
import SwiftUI

final class Client: ObservableObject {
  @Published var page = Page.control { didSet { announce() } }
  @Published private(set) var state = Snapshot()
  @Published private(set) var online = false
  @Published private(set) var demo = false
  @Published private(set) var macs = PairedMacs()
  @Published private(set) var busy = false
  @Published var toast = ""
  @Published var settings = false
  @Published var sheet: Panel?
  @Published var confirm: Confirmation?
  private var active = false
  private var link: Link?
  private var timer: Timer?
  private var retry: DispatchWorkItem?
  private var clear: DispatchWorkItem?
  private var timeout: DispatchWorkItem?
  private let account = "companion-v1"
  private var loaded = false
  private var paired: Bool { macs.selected != nil }
  var available: Bool { online || demo }
  var status: String {
    if demo { return "Demo mode" }
    guard let mac = macs.selected else { return macs.entries.isEmpty ? "Pair Mac" : "Choose Mac" }
    let label = macs.label(for: mac)
    return online ? label : "Connecting · " + label
  }
  init() {
    UIDevice.current.isBatteryMonitoringEnabled = true
    #if DEBUG
      if testingSwitcher {
        macs.add(Pairing())
        macs.learnHost("Office")
        macs.add(Pairing())
        macs.learnHost("Studio")
        loaded = true
        return
      }
    #endif
    do {
      macs = try PairedMacs.load(Vault.readData(account: account))
      loaded = true
    } catch { toast = "Keychain unavailable. Unlock the iPad and reopen the app." }
    settings = !paired
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-demo") {
        showDemo()
        if let value = ProcessInfo.processInfo.environment["DEMO_PAGE"],
          let p = Page(rawValue: value)
        {
          page = p
        }
      }
    #endif
  }
  func display(_ msg: String) {
    clear?.cancel()
    toast = msg
    let task = DispatchWorkItem { [weak self] in self?.toast = "" }
    clear = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: task)
  }
  #if DEBUG
    private var testingSwitcher: Bool {
      ProcessInfo.processInfo.arguments.contains("-test-switcher")
    }
  #endif

  private func save(_ updated: PairedMacs) -> Bool {
    guard loaded else {
      display("Cannot read saved Macs. Unlock the iPad and reopen the app.")
      return false
    }
    if updated == macs { return true }
    do {
      #if DEBUG
        if testingSwitcher {
          macs = updated
          return true
        }
      #endif
      let data = updated.entries.isEmpty ? nil : try JSONEncoder().encode(updated)
      try Vault.saveData(data, account: account)
      macs = updated
      return true
    } catch {
      display("Could not update Keychain.")
      return false
    }
  }

  func addMac(_ pairing: Pairing) {
    var updated = macs
    updated.add(pairing)
    activate(updated)
  }
  func selectMac(_ id: UUID) {
    var updated = macs
    updated.select(id)
    guard updated.selectedID == id else { return }
    activate(updated)
  }
  private func activate(_ updated: PairedMacs) {
    guard !busy else {
      display("Wait for the current command to finish.")
      return
    }
    let switching = demo || updated.selected?.pairing != macs.selected?.pairing
    guard save(updated) else { return }
    settings = false
    if switching {
      demo = false
      disconnect()
      clear?.cancel()
      toast = ""
    }
    connect()
  }
  func forgetMac(_ id: UUID) {
    guard !busy else {
      display("Wait for the current command to finish.")
      return
    }
    let current = macs.selectedID == id
    var updated = macs
    updated.forget(id)
    guard save(updated) else { return }
    if current && !demo { disconnect() }
  }
  func renameMac(_ id: UUID, to name: String) {
    var updated = macs
    updated.rename(id, to: name)
    _ = save(updated)
  }
  func foreground(_ value: Bool) {
    active = value
    if active { connect() } else { disconnect() }
  }
  func showDemo() {
    disconnect()
    demo = true
    state = .example
    settings = false
  }
  func exitDemo() {
    demo = false
    state = Snapshot()
    settings = !paired
    connect()
  }
  private func disconnect() {
    retry?.cancel()
    timer?.invalidate()
    timeout?.cancel()
    busy = false
    let old = link
    link = nil
    old?.stop()
    online = false
    if !demo {
      state = Snapshot()
      sheet = nil
      confirm = nil
    }
  }
  private func connect() {
    guard active, !demo, link == nil, let credential = macs.selected?.pairing else { return }
    #if DEBUG
      if testingSwitcher { return }
    #endif
    let peer = Link(NWConnection(to: credential.endpoint, using: credential.parameters))
    link = peer
    peer.ready = { [weak self] in
      self?.announce()
      self?.timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
        self?.announce()
      }
    }
    peer.received = { [weak self, weak peer] packet in
      guard let self, let peer, self.link === peer else { return }
      if let snap = packet.state {
        if self.macs.selected?.host != String(snap.host.prefix(128)) {
          var updated = self.macs
          updated.learnHost(snap.host)
          _ = self.save(updated)
        }
        self.online = true
        self.state = snap
      }
      if let msg = packet.feedback {
        self.busy = false
        self.timeout?.cancel()
        self.display(msg)
      }
    }
    peer.ended = { [weak self, weak peer] in
      guard let self, self.link === peer else { return }
      self.disconnect()
      let work = DispatchWorkItem { [weak self] in self?.connect() }
      self.retry = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }
    peer.start()
  }
  private func announce() { link?.send(Packet(page: page)) }
  enum Confirmation {
    case closePane(Session, TabTarget)
    case closeTab(TabTarget)
    case run(Action, Session, String)
  }

  func choose(_ a: Action) {
    guard confirm == nil else { return }
    switch a {
    case .closePane:
      guard let pane = state.focused, let tab = state.activeTab else {
        display("Select a Herdr pane first.")
        return
      }
      confirm = .closePane(pane, tab)
    case .closeTab:
      guard let tab = state.activeTab else {
        display("Select a Herdr tab first.")
        return
      }
      confirm = .closeTab(tab)
    case _ where a.requiresProject:
      guard let session = state.focused, let folder = state.projectFolder else {
        display("Choose a local project space first.")
        return
      }
      confirm = .run(a, session, folder)
    default:
      send(a)
    }
  }

  func approve(_ confirmation: Confirmation) {
    switch confirmation {
    case .closePane(let pane, let tab):
      guard let focused = state.focused, focused.id == pane.id, focused.pane == pane.pane,
        state.activeTab == tab
      else {
        display("Pane changed. Select the pane again.")
        return
      }
      submit(
        Request(
          action: .closePane, target: pane.id, tabID: tab.id, paneID: pane.pane,
          paneCloseConfirmed: true))
    case .closeTab(let tab):
      guard tab == state.activeTab else {
        display("Tab changed. Select the tab again.")
        return
      }
      submit(Request(action: .closeTab, tabID: tab.id))
    case .run(let action, let session, let folder):
      guard state.projectFolder == folder else {
        display("Project folder changed. Confirm the folder again.")
        return
      }
      submit(Request(action: action, target: session.id, confirmedFolder: folder))
    }
  }

  func send(_ a: Action, id: String? = nil) {
    if a == .closePane || a == .closeTab || a.requiresProject {
      choose(a)
      return
    }
    submit(Request(action: a, target: id ?? state.current))
  }

  private func submit(_ request: Request) {
    guard available, !busy else { return }
    if request.action.requiresTarget && (request.target == nil || request.target != state.current) {
      display("Select the intended terminal again.")
      return
    }
    if demo {
      if request.action == .focus { state.current = request.target }
      display("Demo · No command sent")
      return
    }
    busy = true
    link?.send(Packet(request: request))
    let t = DispatchWorkItem { [weak self] in
      self?.display("No reply. Check the Mac before retrying.")
      self?.link?.stop()
    }
    timeout = t
    DispatchQueue.main.asyncAfter(deadline: .now() + 20, execute: t)
  }
}
enum Panel: Identifiable {
  case workspace, usage
  var id: String {
    switch self {
    case .workspace: return "workspace"
    case .usage: return "usage"
    }
  }
}
extension Snapshot {
  static var example: Snapshot {
    let rows = [
      ["Claude", "Review navigation", "orbit-web", "blocked"],
      ["Codex", "Update API schema", "orbit-api", "blocked"],
      ["Claude", "Run test suite", "orbit-web", "working"],
      ["Codex", "Build icon set", "design-kit", "done"], ["Codex", "Editor", "orbit-web", "idle"],
    ]
    let sessions = rows.enumerated().map { i, r in
      Session(
        id: "t" + String(i), pane: "Pane " + String(i + 1), app: r[0], name: r[1], space: r[2],
        tab: r[1], status: r[3])
    }
    var days: [Day] = []
    for i in 0..<7 {
      let date = Calendar.current.date(byAdding: .day, value: i - 6, to: Date())!
      days.append(
        Day(
          id: date, claude: [67, 42, 76, 52, 84, 59, 90][i] * 20000,
          codex: [40, 63, 39, 76, 60, 28, 47][i] * 20000))
    }
    let remote = Usage(
      claude: Limits(short: 65, week: 51, shortReset: Date() + 8100, weekReset: Date() + 281000),
      codex: Limits(short: 81, week: 60, shortReset: Date() + 6600, weekReset: Date() + 350000),
      days: days.map { Day(id: $0.id, claude: ($0.claude ?? 0) / 2, codex: ($0.codex ?? 0) / 2) },
      claudeToday: TokenCounts(input: 300000, output: 50000, cached: 550000, total: 900000),
      codexToday: TokenCounts(input: 430000, output: 40000, cached: 350000, total: 470000),
      updated: Date())
    var combined = remote
    combined.days = days.map {
      Day(id: $0.id, claude: ($0.claude ?? 0) * 3 / 2, codex: ($0.codex ?? 0) * 3 / 2)
    }
    combined.claudeToday = TokenCounts(
      input: 960000, output: 145000, cached: 1_595_000, total: 2_700_000)
    combined.codexToday = TokenCounts(
      input: 1_303_000, output: 107000, cached: 970000, total: 1_410_000)
    return Snapshot(
      activeTab: TabTarget(id: "demo", space: "orbit-web", name: "Editor"), host: "Demo",
      sessions: sessions, current: "t4", herdr: true,
      usage: Usage(
        claude: Limits(short: 72, week: 54, shortReset: Date() + 8100, weekReset: Date() + 281000),
        codex: Limits(short: 86, week: 62, shortReset: Date() + 6600, weekReset: Date() + 350000),
        days: days,
        claudeToday: TokenCounts(input: 660000, output: 95000, cached: 1_045_000, total: 1_800_000),
        codexToday: TokenCounts(input: 873000, output: 67000, cached: 620000, total: 940000),
        updated: Date()),
      sharedUsage: SharedUsage(remote: remote, combined: combined, online: ["studio.local"]),
      local: LocalAI(
        state: "Online", transport: "HTTPS · Custom CA", speed: 54, memory: 19, waiting: 0, tokens: 702000,
        models: ["Qwen Coder", "DeepSeek Coder"]))
  }
}
