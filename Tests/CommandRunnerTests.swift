import XCTest

@testable import Core

final class CommandRunnerTests: XCTestCase {
  func testDrainsOutputLargerThanPipe() throws {
    let data = try Core.run("/usr/bin/head", ["-c", "262144", "/dev/zero"])
    XCTAssertEqual(data.count, 262144)
    XCTAssertThrowsError(try Core.run("/usr/bin/false"))
  }

  func testTimeoutWhenDescendantKeepsOutputOpen() {
    assertTimeout("sleep 3 & exit 0")
  }

  func testTimeoutWhenProcessIgnoresTerminationAndClosesOutput() {
    assertTimeout("trap '' TERM; exec 1>&-; exec /bin/sleep 3")
  }

  private func assertTimeout(_ script: String) {
    let start = DispatchTime.now()
    XCTAssertThrowsError(try Core.run("/bin/sh", ["-c", script], timeout: 0.2)) { error in
      XCTAssertTrue(error.localizedDescription.contains("timed out"), error.localizedDescription)
    }
    XCTAssertLessThan(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds, 2_000_000_000)
    XCTAssertNoThrow(try Core.run("/usr/bin/true"))
  }
}
