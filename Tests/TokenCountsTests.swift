import XCTest
@testable import Core

final class TokenCountsTests: XCTestCase {
  func testClaudeCountsBothCacheKinds() {
    let counts = TokenCounts.claude([
      "input_tokens": 2, "output_tokens": 7, "cache_read_input_tokens": 20,
      "cache_creation_input_tokens": 5,
    ])
    XCTAssertEqual(counts, TokenCounts(input: 2, output: 7, cached: 25, total: 34))
  }

  func testCodexSubsetsAreNotAddedTwice() {
    var counts = TokenCounts.codex([
      "input_tokens": 80, "output_tokens": 20, "cached_input_tokens": 75,
      "reasoning_output_tokens": 15, "total_tokens": 100,
    ])
    counts += .codex(["input_tokens": 4, "output_tokens": 1])
    XCTAssertEqual(counts, TokenCounts(input: 84, output: 21, cached: 75, total: 105))
  }

  func testMissingProviderRemainsAbsent() throws {
    let usage = Usage(claudeToday: TokenCounts())
    let packet = try JSONEncoder().encode(usage)
    let decoded = try JSONDecoder().decode(Usage.self, from: packet)
    XCTAssertEqual(decoded.claudeToday?.total, 0)
    XCTAssertNil(decoded.codexToday)
  }
}
