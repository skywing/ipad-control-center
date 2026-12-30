import XCTest

final class DeckTests: XCTestCase {
  @MainActor func swipe(_ app: XCUIApplication, back: Bool = false) {
    let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.80, dy: 0.53))
    let b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.20, dy: 0.53))
    (back ? b : a).press(forDuration: 0.05, thenDragTo: back ? a : b)
  }
  @MainActor func testSwitchSavedMacs() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-test-switcher"]
    app.launch()
    let header = app.buttons["mac-switcher"]
    XCTAssertTrue(header.waitForExistence(timeout: 8))
    XCTAssertTrue(header.label.contains("Studio"), header.label)
    header.tap()
    XCTAssertTrue(app.buttons["Add Mac"].waitForExistence(timeout: 4))
    app.buttons["select-Office"].tap()
    XCTAssertTrue(header.waitForExistence(timeout: 4))
    XCTAssertTrue(header.label.contains("Office"), header.label)
    header.tap()
    XCTAssertTrue(app.buttons["select-Studio"].waitForExistence(timeout: 4))
    app.buttons["Manage Office"].tap()
    app.buttons["Forget Mac"].firstMatch.tap()
    let alert = app.alerts["Forget this Mac?"]
    XCTAssertTrue(alert.waitForExistence(timeout: 4))
    alert.buttons["Forget Mac"].tap()
    XCTAssertFalse(app.buttons["select-Office"].exists)
    app.buttons["select-Studio"].tap()
    XCTAssertTrue(header.waitForExistence(timeout: 4))
    XCTAssertTrue(header.label.contains("Studio"), header.label)
  }
  @MainActor func testFivePageNavigationAndWorkspaceControls() {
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
    XCTAssertTrue(app.staticTexts["01   /   05"].exists)
    for name in ["Monitor", "Local AI", "Agents", "Mac"] {
      swipe(app)
      XCTAssertTrue(app.staticTexts[name].waitForExistence(timeout: 4), name)
      if name == "Local AI" {
        XCTAssertTrue(app.staticTexts["HTTPS · Custom CA"].waitForExistence(timeout: 4))
      }
      if name == "Monitor" {
        let picker = app.segmentedControls.firstMatch
        for (mode, input) in [("Remote", "300K"), ("Combined", "960K"), ("Local", "660K")] {
          picker.buttons[mode].tap()
          XCTAssertTrue(app.staticTexts[input].waitForExistence(timeout: 3))
        }
        picker.buttons["Combined"].tap()
        app.buttons["Usage details"].tap()
        XCTAssertTrue(
          app.navigationBars["Combined · Daily token estimates"].waitForExistence(timeout: 4))
        app.buttons["Done"].firstMatch.tap()
        picker.buttons["Local"].tap()
        let chart = app.staticTexts["Daily tokens"]
        let table = app.staticTexts["Today’s usage"]
        XCTAssertLessThan(chart.frame.maxX, table.frame.minX)
        for row in ["Input", "Output", "Cached", "Total"] {
          XCTAssertTrue(app.staticTexts[row].isHittable)
        }
      }
    }
    XCTAssertTrue(app.staticTexts["05   /   05"].exists)
    swipe(app)
    XCTAssertTrue(app.staticTexts["Mac"].waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["Edit grid"].exists)
    swipe(app, back: true)
    XCTAssertTrue(app.staticTexts["Agents"].waitForExistence(timeout: 4))
  }
}
