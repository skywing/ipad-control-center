import XCTest

final class DeckTests: XCTestCase {
  @MainActor func swipe(_ app: XCUIApplication, back: Bool = false) {
    let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.53))
    let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.53))
    (back ? b : a).press(forDuration: 0.05, thenDragTo: back ? a : b)
  }
  @MainActor func testNavigationAndPromptPreview() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-demo"]
    app.launch()
    XCUIDevice.shared.orientation = .landscapeLeft
    XCTAssertTrue(app.staticTexts["Control"].waitForExistence(timeout: 8))
    let rows = [
      ["Sidebar", "Go to", "Close tab", "New tab"],
      ["Previous workspace", "Next workspace", "Previous tab", "Next tab"],
      ["Zoom pane", "Close pane", "Split right", "Split down"],
    ]
    let frames = rows.map { row in row.map { label in app.buttons[label].firstMatch.frame } }
    for row in frames {
      XCTAssertTrue(
        zip(row, row.dropFirst()).allSatisfy { $0.maxX <= $1.minX && abs($0.midY - $1.midY) < 2 })
    }
    for (above, below) in zip(frames, frames.dropFirst()) {
      XCTAssertLessThan(above[0].maxY, below[0].minY)
    }
    for label in rows[1] {
      XCTAssertTrue(app.buttons[label].isHittable)
    }
    for removed in ["New Claude", "New Codex", "Terminal", "Zoom in pane", "Zoom out pane"] {
      XCTAssertFalse(app.buttons[removed].exists)
    }
    app.buttons["Close tab"].firstMatch.tap()
    let tab = app.alerts["Close tab?"]
    XCTAssertTrue(tab.waitForExistence(timeout: 4))
    XCTAssertTrue(tab.buttons["Close tab"].exists)
    tab.buttons["Cancel"].tap()

    let pane = app.alerts["Close pane?"]
    let submitted = app.staticTexts["Demo · No command sent"]
    app.buttons["Close pane"].tap()
    XCTAssertTrue(pane.waitForExistence(timeout: 4))
    XCTAssertTrue(
      pane.staticTexts.containing(
        NSPredicate(format: "label CONTAINS 'Pane 5' AND label CONTAINS 'Codex'")
      ).firstMatch.exists)
    XCTAssertFalse(submitted.exists)
    pane.buttons["Cancel"].tap()
    XCTAssertFalse(submitted.exists)
    app.buttons["Close pane"].tap()
    XCTAssertTrue(pane.waitForExistence(timeout: 4))
    pane.buttons["Confirm close"].tap()
    XCTAssertTrue(submitted.waitForExistence(timeout: 3))
    swipe(app)
    XCTAssertTrue(app.staticTexts["Automation"].waitForExistence(timeout: 4))
    app.buttons["Review"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Send"].waitForExistence(timeout: 4))
    app.buttons["Cancel"].firstMatch.tap()
    for name in ["Monitor", "Local AI", "Agents", "Mac", "Custom"] {
      swipe(app)
      XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 4), name)
    }
    app.buttons["Edit grid"].firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Shortcut grid"].waitForExistence(timeout: 4))
    app.buttons["Cancel"].firstMatch.tap()
    swipe(app, back: true)
    XCTAssertTrue(app.staticTexts["Mac"].waitForExistence(timeout: 4))
  }
}
