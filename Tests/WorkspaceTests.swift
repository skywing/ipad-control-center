import XCTest

@testable import Core

final class WorkspaceTests: XCTestCase {
  func fixture(_ status: String = "idle", app: String = "codex", overlay: Bool = false) -> Workspace
  {
    let term: Object = ["terminal": "t1", "pane": "p1", "app": app, "status": status]
    let tab: Object = ["id": "tab1", "active": true, "name": "Editor", "terminals": [term]]
    let space: Object = [
      "name": "My project", "active": true, "folder": "/tmp/project", "tabs": [tab],
    ]
    return Workspace(
      ["spaces": [space]],
      ["tab": "tab1", "focused_pane": "p1", "overlays": overlay ? ["picker"] : []])
  }
  func testCloseTargetsOnlyTheConfirmedActiveTab() throws {
    let close = Request(action: .closeTab, tabID: "tab1")
    let args = try fixture().closeArguments(for: close)
    XCTAssertEqual(args["id"] as? String, "tab1")
    XCTAssertEqual(args["confirmed"] as? Bool, true)
    XCTAssertThrowsError(try fixture().closeArguments(for: Request(action: .closeTab)))
    XCTAssertThrowsError(
      try fixture().closeArguments(for: Request(action: .closeTab, tabID: "other")))
    XCTAssertThrowsError(try fixture(overlay: true).closeArguments(for: close))
  }
  func testZoomRequiresFocusedTerminal() throws {
    XCTAssertTrue(Action.zoom.requiresTarget)
    XCTAssertEqual(try fixture().validate(Request(action: .zoom, target: "t1")).pane, "p1")
    XCTAssertThrowsError(try fixture(overlay: true).validate(Request(action: .zoom, target: "t1")))
    XCTAssertThrowsError(try fixture().validate(Request(action: .zoom, target: "other")))
  }

  func testClosePaneRejectsUnconfirmedRequests() throws {
    let oldRequest = Data(
      #"{"action":"closePane","target":"t1","tabID":"tab1","paneID":"p1"}"#.utf8)
    var request = try JSONDecoder().decode(Request.self, from: oldRequest)
    XCTAssertThrowsError(try fixture().validate(request))
    request.paneCloseConfirmed = false
    XCTAssertThrowsError(try fixture().validate(request))
    request.paneCloseConfirmed = true
    let encoded = try JSONEncoder().encode(request)
    XCTAssertEqual(
      try fixture().validate(JSONDecoder().decode(Request.self, from: encoded)).pane, "p1")
  }

  func testClosePaneRequiresSameTabPaneAndTerminal() throws {
    XCTAssertTrue(Action.closePane.requiresTarget)
    let close = Request(
      action: .closePane, target: "t1", tabID: "tab1", paneID: "p1", paneCloseConfirmed: true)
    XCTAssertThrowsError(try fixture(overlay: true).validate(close))
    for key in [\Request.target, \Request.tabID, \Request.paneID] {
      var changed = close
      changed[keyPath: key] = "different"
      XCTAssertThrowsError(try fixture().validate(changed))
      changed[keyPath: key] = nil
      XCTAssertThrowsError(try fixture().validate(changed))
    }
  }
  func testLegacyZoomShortcutsUseTheToggle() throws {
    let saved = Data(#"["zoom","zoomOut","closePane"]"#.utf8)
    XCTAssertEqual(
      try JSONDecoder().decode([Action].self, from: saved), [.zoom, .zoom, .closePane])
  }
  func testProjectCommandsRequireTheConfirmedLocalFolder() throws {
    var workspace = fixture()
    let folder = try XCTUnwrap(workspace.projectFolder)
    for action in [Action.dev, .tests, .startCoding, .reviewChanges, .endSession] {
      let request = Request(action: action, target: "t1", confirmedFolder: folder)
      XCTAssertNoThrow(try workspace.validate(request))
      XCTAssertThrowsError(try workspace.validate(Request(action: action, target: "t1")))
      workspace.projectFolder = "/different"
      XCTAssertThrowsError(try workspace.validate(request))
      workspace.projectFolder = nil
      XCTAssertThrowsError(try workspace.validate(request))
      workspace.projectFolder = folder
    }
  }

  func testIdlePrompt() {
    let w = fixture()
    XCTAssertEqual(w.current, "t1")
    XCTAssertEqual(
      w.projectFolder, URL(fileURLWithPath: "/tmp/project").resolvingSymlinksInPath().path)
    XCTAssertNoThrow(try w.validate(Request(action: .prompt, target: "t1", message: "Review")))
  }
  func testRejectPrompts() {
    let send = Request(action: .prompt, target: "t1", message: "Review")
    for w in [fixture("working"), fixture("blocked"), fixture(app: "zsh"), fixture(overlay: true)] {
      XCTAssertThrowsError(try w.validate(send))
    }
    for text in [" ", String(repeating: "x", count: 16001), "a\0b"] {
      XCTAssertThrowsError(
        try fixture().validate(Request(action: .prompt, target: "t1", message: text)))
    }
    XCTAssertThrowsError(try fixture().validate(Request(action: .dev, target: "gone")))
    XCTAssertThrowsError(try fixture().validate(Request(action: .focus, target: "gone")))
  }
  func testAgentSelection() throws {
    var state = Snapshot()
    state.sessions = fixture("blocked").sessions
    state.sessions.append(
      Session(
        id: "t2", pane: "p2", app: "claude-code", name: "Tests", space: "API", tab: "Code",
        status: "blocked"))
    state.current = "t1"
    XCTAssertEqual(state.next("blocked")?.id, "t2")
    state.current = "t2"
    XCTAssertEqual(state.next("blocked")?.id, "t1")
    XCTAssertNil(state.next("done"))
    let data = try JSONEncoder().encode(Packet(state: state))
    XCTAssertEqual(
      try JSONDecoder().decode(Packet.self, from: data).state?.sessions, state.sessions)
  }
  func testNoArbitraryAction() {
    XCTAssertThrowsError(
      try JSONDecoder().decode(Request.self, from: Data(#"{"action":"arbitrary"}"#.utf8)))
  }
}
