import XCTest

@testable import Core

final class WorkspaceTests: XCTestCase {
  func fixture(_ status: String = "idle", app: String = "codex", overlay: Bool = false) -> Workspace
  {
    let term: Object = ["terminal": "t1", "pane": "p1", "app": app, "status": status]
    let tab: Object = ["active": true, "name": "Editor", "terminals": [term]]
    let space: Object = [
      "name": "My project", "active": true, "folder": "/tmp/project", "tabs": [tab],
    ]
    return Workspace(
      ["spaces": [space]], ["focused_pane": "p1", "overlays": overlay ? ["picker"] : []])
  }
  func testIdlePrompt() {
    let w = fixture()
    XCTAssertEqual(w.current, "t1")
    XCTAssertEqual(w.folder, "/tmp/project")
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
