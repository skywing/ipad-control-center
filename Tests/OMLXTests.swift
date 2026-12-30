import Security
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

extension OMLXTests {
  func testTLSSettingsUseHTTPSPortAndKeepLocalKey() throws {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    for (settings, port) in [
      (#"{"enabled":true}"#, 18443),
      (#"{"enabled":true,"port":19443}"#, 19443),
    ] {
      let text = #"{"server":{"port":14334},"auth":{"api_key":"local-only"},"tls":\#(settings)}"#
      try Data(text.utf8).write(to: file)
      let endpoint = try OMLXEndpoint.local(settings: file)
      XCTAssertEqual(endpoint.base.scheme, "https")
      XCTAssertEqual(endpoint.base.host, OMLXEndpoint.localHost)
      XCTAssertEqual(endpoint.base.port, port)
      XCTAssertEqual(
        endpoint.request(.stats).value(forHTTPHeaderField: "Authorization"), "Bearer local-only")
      XCTAssertNil(endpoint.rootDER)
    }
    try Data(#"{"server":{"port":14334},"tls":{"enabled":true,"port":0}}"#.utf8).write(to: file)
    XCTAssertThrowsError(try OMLXEndpoint.local(settings: file))
    try Data(#"{"server":{"port":14334},"tls":{"enabled":false,"port":18443}}"#.utf8).write(
      to: file)
    XCTAssertEqual(
      try OMLXEndpoint.local(settings: file).base.absoluteString, "http://127.0.0.1:14334")
  }

  func testPreviousSettingsStillUseSystemTrust() throws {
    let data = Data(#"{"base":"https://example.local:8443","key":"test"}"#.utf8)
    let old = try JSONDecoder().decode(OMLXEndpoint.self, from: data)
    XCTAssertNil(old.rootDER)
    XCTAssertEqual(old.base.port, 8443)
    XCTAssertNoThrow(try OMLXSessionDelegate(endpoint: old))
  }

  func testRejectInvalidCertificateData() {
    for data in [Data(), Data("invalid".utf8), Data(repeating: 0, count: 65537)] {
      XCTAssertThrowsError(try OMLXRoot(data))
    }
  }

  func testRootImportAndEndpointStorage() throws {
    // Use a system CA in memory. No certificate fixture is packaged or checked in.
    var anchors: CFArray?
    XCTAssertEqual(SecTrustCopyAnchorCertificates(&anchors), errSecSuccess)
    let certificates = try XCTUnwrap(anchors as? [SecCertificate])
    let root = try XCTUnwrap(
      certificates.lazy.compactMap {
        try? OMLXRoot(SecCertificateCopyData($0) as Data)
      }.first)
    let pem =
      "-----BEGIN CERTIFICATE-----\n"
      + root.der.base64EncodedString(options: .lineLength64Characters)
      + "\n-----END CERTIFICATE-----\n"
    XCTAssertEqual(try OMLXRoot(Data(pem.utf8)).der, root.der)
    XCTAssertThrowsError(try OMLXRoot(Data((pem + pem).utf8)))
    XCTAssertThrowsError(try OMLXRoot(Data((pem + "private material").utf8)))
    XCTAssertThrowsError(try OMLXRoot(root.der, now: root.expires))
    XCTAssertThrowsError(try OMLXEndpoint(address: "http://localhost:14334", key: "", root: root))
    let endpoint = try OMLXEndpoint(address: "https://example.local:18443", key: "test", root: root)
    let decoded = try JSONDecoder().decode(OMLXEndpoint.self, from: JSONEncoder().encode(endpoint))
    XCTAssertEqual(decoded, endpoint)
    XCTAssertNil(try decoded.changingRoot(nil).rootDER)
    XCTAssertTrue(try decoded.changingRoot(nil).hasKey)
  }
}
