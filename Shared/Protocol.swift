import Foundation

struct Session: Codable, Identifiable, Equatable {
  let id, pane, app, name, space, tab, status: String
  var agent: Bool { ["claude", "claude-code", "codex"].contains(app.lowercased()) }
  var ready: Bool { agent && ["idle", "done"].contains(status) }
  var title: String { name.isEmpty ? app : name }
  var location: String { [space, tab, pane].joined(separator: " / ") }
}
struct Limits: Codable {
  var short: Double?
  var week: Double?
  var shortReset: Date?
  var weekReset: Date?
  var shortRecorded: Date?
  var weekRecorded: Date?
}
struct TokenCounts: Codable, Equatable {
  var input = 0
  var output = 0
  var cached = 0
  var total = 0

  static func += (lhs: inout Self, rhs: Self) {
    lhs.input += rhs.input
    lhs.output += rhs.output
    lhs.cached += rhs.cached
    lhs.total += rhs.total
  }
}
struct Day: Codable, Identifiable {
  var id: Date
  var claude: Int?
  var codex: Int?
}
struct Usage: Codable {
  var claude = Limits(), codex = Limits()
  var days: [Day] = []
  var claudeToday: TokenCounts?
  var codexToday: TokenCounts?
  var updated: Date?
}
struct LocalAI: Codable {
  var state = "Checking"
  var serverName: String?
  var transport: String?
  var speed: Double?
  var memory: Double?
  var waiting: Int?
  var tokens: Int?
  var models: [String] = []
}
struct TabTarget: Codable, Equatable {
  let id, space, name: String
}
struct Snapshot: Codable {
  var activeTab: TabTarget?
  var projectFolder: String?
  var host = HostName.value
  var sessions: [Session] = []
  var current: String?
  var herdr = false
  var usage = Usage()
  var sharedUsage: SharedUsage?
  var local = LocalAI()
  var focused: Session? { sessions.first { $0.id == current } }
  var agents: [Session] { sessions.filter(\.agent) }
  func next(_ status: String) -> Session? {
    let matches = agents.filter { $0.status == status }
    guard let index = matches.firstIndex(where: { $0.id == current }) else { return matches.first }
    return matches[(index + 1) % matches.count]
  }
}
enum HostName {
  #if os(macOS)
    static let value = Host.current().localizedName ?? "Mac"
  #else
    static let value = "Mac"
  #endif
}
enum Page: String, CaseIterable, Codable, Identifiable {
  case control = "Control"
  case monitor = "Monitor"
  case local = "Local AI"
  case agents = "Agents"
  case mac = "Mac"
  var id: Self { self }
}
enum Action: String, Codable, CaseIterable, Identifiable {
  case focus, splitRight, splitDown, sidebar, goTo, claude, codex, shell, tab, closeTab, zoom,
    closePane
  case previousWorkspace, nextWorkspace, previousTab, nextTab
  case prompt, tests, dev, status, diff, refresh, dashboard
  case code, terminal, safari, herdr, left, right, maximize, restore, screenshot, mute, quieter,
    louder
  case startCoding, reviewChanges, docs, focusMode, endSession
  var id: Self { self }
  init(from decoder: Decoder) throws {
    let container = try decoder.singleValueContainer()
    let value = try container.decode(String.self)
    // Saved shortcut grids used "zoom" and "zoomOut" for the two directions.
    guard let action = Action(rawValue: value == "zoomOut" ? "zoom" : value) else {
      throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown action")
    }
    self = action
  }
  var requiresProject: Bool {
    [.tests, .dev, .startCoding, .endSession, .reviewChanges].contains(self)
  }
  var requiresTarget: Bool {
    if requiresProject { return true }
    return [
      .prompt, .status, .diff, .splitRight, .splitDown, .zoom, .closePane, .shell,
      .docs, .tab, .claude, .codex,
    ].contains(self)
  }
}
struct Request: Codable {
  let action: Action
  var target: String?
  var message: String?
  var tabID: String?
  var paneID: String?
  var paneCloseConfirmed: Bool?
  var confirmedFolder: String?
}
struct Packet: Codable {
  var page: Page?
  var request: Request?
  var state: Snapshot?
  var feedback: String?
}
