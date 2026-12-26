import XCTest

@testable import Core

final class ClaudeLimitsTests: XCTestCase {
  private let root = FileManager.default.temporaryDirectory.appendingPathComponent(
    UUID().uuidString)
  private let now = Date(timeIntervalSince1970: 1000)
  override func tearDown() {
    try? FileManager.default.removeItem(at: root)
    super.tearDown()
  }
  private func write(_ directory: String, _ json: String) throws {
    let path = root.appendingPathComponent(directory)
    try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
    try Data(json.utf8).write(to: path.appendingPathComponent("claude.json"))
  }
  func testExistingStatusLine() throws {
    try write(
      "herdr-deck",
      #"{"short":{"used":13,"reset":2000},"week":{"used":3,"reset":9000},"context":40}"#)
    let result = Limits.claude(in: root, now: now)
    XCTAssertEqual(result.short, 87)
    XCTAssertEqual(result.week, 97)
    XCTAssertEqual(result.shortReset?.timeIntervalSince1970, 2000)
    XCTAssertEqual(result.weekReset?.timeIntervalSince1970, 9000)
  }
  func testOwnSnapshotWinsPerValidWindow() throws {
    try write(
      "ipad-control-center",
      #"{"five_hour":{"used":0,"reset":2000},"seven_day":{"used":65,"reset":1000}}"#)
    try write(
      "herdr-deck", #"{"short":{"used":50,"reset":3000},"week":{"used":25.5,"reset":4000}}"#)
    let result = Limits.claude(in: root, now: now)
    XCTAssertEqual(result.short, 100)
    XCTAssertEqual(result.week, 74.5)
  }
  func testNoReadingFromInvalidOrExpiredData() throws {
    XCTAssertNil(Limits.claude(in: root, now: now).short)
    try write("ipad-control-center", "invalid")
    try write("herdr-deck", #"{"short":{"used":20,"reset":900},"week":{"used":110,"reset":4000}}"#)
    let result = Limits.claude(in: root, now: now)
    XCTAssertNil(result.short)
    XCTAssertNil(result.week)
  }
}
