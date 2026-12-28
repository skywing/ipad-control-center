import AppKit
import XCTest

@testable import Core

final class UsageClipboardTests: XCTestCase {
  func testPrivateClipboardExpiryAndReplacement() {
    let board = NSPasteboard.withUniqueName()
    let replacement = NSPasteboard.withUniqueName()
    defer {
      board.releaseGlobally()
      replacement.releaseGlobally()
    }
    for pasteboard in [board, replacement] {
      XCTAssertTrue(UsageClipboard.copy("sample", to: pasteboard, lifetime: 0.1))
      XCTAssertEqual(pasteboard.string(forType: .string), "sample")
      for marker in ["org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType"] {
        XCTAssertTrue(pasteboard.types?.contains(.init(marker)) == true)
      }
    }
    replacement.clearContents()
    replacement.setString("later copy", forType: .string)
    let done = expectation(description: "Clipboard expiry")
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
      XCTAssertNil(board.string(forType: .string))
      XCTAssertEqual(replacement.string(forType: .string), "later copy")
      done.fulfill()
    }
    wait(for: [done], timeout: 2)
  }
}
