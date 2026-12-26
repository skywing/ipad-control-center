import XCTest

@testable import Core

final class OMLXTests: XCTestCase {
  func testSeparateCustomKeyAndBasePath() throws {
    let s = try OMLXEndpoint(address: " https://studio.local:8443/omlx/ ", key: "custom")
    XCTAssertEqual(s.dashboard.absoluteString, "https://studio.local:8443/omlx/admin")
    XCTAssertEqual(
      s.request(.stats).url?.absoluteString, "https://studio.local:8443/omlx/admin/api/stats")
    XCTAssertEqual(
      s.request(.today).url?.absoluteString,
      "https://studio.local:8443/omlx/admin/api/usage?range=today")
    XCTAssertEqual(s.request(.stats).value(forHTTPHeaderField: "Authorization"), "Bearer custom")
    XCTAssertEqual(try JSONDecoder().decode(OMLXEndpoint.self, from: JSONEncoder().encode(s)), s)
    XCTAssertEqual(s.serverName, "studio.local:8443")
  }

  func testLocalSettingsAndNoCredentialCarryover() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: url) }
    try Data(#"{"server":{"port":8123},"auth":{"api_key":"local-only"}}"#.utf8).write(to: url)
    let local = try OMLXEndpoint.local(settings: url)
    XCTAssertEqual(local.dashboard.absoluteString, "http://127.0.0.1:8123/admin")
    XCTAssertEqual(
      local.request(.stats).value(forHTTPHeaderField: "Authorization"), "Bearer local-only")
    let other = try OMLXEndpoint(address: "https://other.local", key: "")
    XCTAssertNil(other.request(.stats).value(forHTTPHeaderField: "Authorization"))
  }

  func testValidation() throws {
    for invalid in [
      "", "studio.local", "https://user:secret@server.local", "http://studio.local:8000",
      "https://host:99999", "ftp://host", "https://host/?token=x", "https://host#frag",
      "https://host/v1/", "https://host/admin",
    ] {
      XCTAssertThrowsError(try OMLXEndpoint(address: invalid, key: "x"), invalid)
    }
    XCTAssertThrowsError(try OMLXEndpoint(address: "https://server.local", key: "a\nb"))
    XCTAssertNoThrow(
      try OMLXEndpoint(address: "http://192.168.1.15:8000", key: "x", allowHTTP: true))
  }
}
