import Network
import XCTest

@testable import Core

final class UsageSharingTests: XCTestCase {
  func testIndependentInvitations() throws {
    let peer = UsagePeer(host: "studio.local", port: 14335, label: "studio.local")
    XCTAssertEqual(try UsagePeer.parse(peer.code), peer)
    XCTAssertNil(Pairing.parse(peer.code))
    XCTAssertThrowsError(try UsagePeer.parse(Pairing().code))
    XCTAssertThrowsError(try UsagePeer.parse("ICU1|host|1|bad|bad"))
  }

  func testEncryptedReport() throws { try transfer(wrongKey: false) }
  func testRejectWrongUsageKey() throws { try transfer(wrongKey: true) }
  private func transfer(wrongKey: Bool) throws {
    let done = expectation(description: "Report")
    var peer = UsagePeer(host: "127.0.0.1", port: 0, label: "test")
    let server = try UsagePublisher(peer: peer, loopback: true)
    var fetch: UsageFetch?
    var reads = 0
    server.status = { [weak server] status in
      guard status == "Listening", let port = server?.port else { return }
      peer.port = port.rawValue
      if wrongKey { peer.secret = Data(repeating: 0, count: 32) }
      fetch = UsageFetch(peer: peer)
      fetch?.start(timeout: 4) { report in
        XCTAssertEqual(report?.buckets.first?.counts.total, wrongKey ? nil : 42)
        done.fulfill()
      }
    }
    server.start { reply in
      reads += 1
      reply(
        UsageReport(buckets: [
          UsageBucket(
            fingerprint: UsageBucket.fingerprint("sample"),
            day: UsageReport.dayKey(Date()), claude: true, counts: TokenCounts(total: 42))
        ]))
    }
    wait(for: [done], timeout: 7)
    XCTAssertEqual(reads, wrongKey ? 0 : 1)
    server.stop()
    fetch?.cancel()
  }
}

extension UsageSharingTests {
  func testCombinedCountsDuplicatesOnlyOnceAndPreservesProvider() throws {
    let now = Date()
    let day = UsageReport.dayKey(now)
    func bucket(_ name: String, _ value: Int, _ claude: Bool = true) -> UsageBucket {
      UsageBucket(
        fingerprint: UsageBucket.fingerprint(name), day: day, claude: claude,
        counts: TokenCounts(input: value, output: 1, cached: 0, total: value + 1))
    }
    let local = UsageReport(buckets: [bucket("synced", 10), bucket("local", 20)])
    let remote = UsageReport(buckets: [
      bucket("synced", 15), bucket("remote", 30), bucket("local", 5, false),
    ])
    let combined = UsageReport.summarize([local, remote, remote], now: now)
    XCTAssertEqual(combined.days.count, 7)
    XCTAssertEqual(combined.claudeToday, TokenCounts(input: 65, output: 3, cached: 0, total: 68))
    XCTAssertEqual(combined.days.last?.claude, 68)
    XCTAssertEqual(combined.codexToday?.total, 6)
    XCTAssertNil(combined.days.first?.claude)
    let data = try JSONEncoder().encode(remote)
    XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("synced"))
  }

  func testAllowanceWindowsUseNewestValidRecordIndependently() {
    let now = Date()
    let older = Limits(
      short: 50, week: 64, shortReset: now + 500, weekReset: now + 3000,
      shortRecorded: now - 30, weekRecorded: now - 20)
    let newer = Limits(
      short: 24, week: 12, shortReset: now + 500, weekReset: now - 1,
      shortRecorded: now - 5, weekRecorded: now - 5)
    let first = UsageReport(claude: newer, codex: older)
    let second = UsageReport(claude: older, codex: newer)
    for reports in [[first, second], [second, first]] {
      let combined = UsageReport.summarize(reports, now: now)
      for provider in [combined.claude, combined.codex] {
        XCTAssertEqual(provider.short, 24)
        XCTAssertEqual(provider.week, 64)
      }
    }
  }

  func testRejectInvalidOrStaleReports() {
    let now = Date()
    XCTAssertFalse(UsageReport(updated: now - 600).valid(at: now))
    XCTAssertFalse(UsageReport(claude: Limits(short: 105)).valid(at: now))
    XCTAssertFalse(
      UsageReport(buckets: [
        UsageBucket(
          fingerprint: UsageBucket.fingerprint("file"), day: UsageReport.dayKey(now),
          claude: false, counts: TokenCounts(total: Int.max))
      ]).valid(at: now))
  }

  func testDisconnectedSourceDoesNotPresentLocalAsRemote() {
    let local = Usage(claudeToday: TokenCounts(total: 42))
    let snapshot = Snapshot(usage: local, sharedUsage: SharedUsage(offline: ["studio.local"]))
    XCTAssertNil(snapshot.usage(for: .remote).claudeToday)
    XCTAssertEqual(snapshot.usage(for: .combined).claudeToday?.total, 42)
  }
}

extension UsageSharingTests {
  func testRevokingAccessWhileReadingDropsReport() throws {
    let done = expectation(description: "Disconnected")
    var peer = UsagePeer(host: "127.0.0.1", port: 0, label: "test")
    let server = try UsagePublisher(peer: peer, loopback: true)
    var fetch: UsageFetch?
    var reading = false
    server.status = { [weak server] state in
      guard state == "Listening", let port = server?.port else { return }
      peer.port = port.rawValue
      fetch = UsageFetch(peer: peer)
      fetch?.start(timeout: 4) { report in
        XCTAssertNil(report)
        done.fulfill()
      }
    }
    server.start { [weak server] reply in
      reading = true
      server?.stop()
      reply(UsageReport())
    }
    wait(for: [done], timeout: 6)
    XCTAssertTrue(reading)
    fetch?.cancel()
  }
}

extension UsageSharingTests {
  func testRapidRequestsBothReceiveReports() throws {
    var peer = UsagePeer(host: "127.0.0.1", port: 0, label: "test")
    let server = try UsagePublisher(peer: peer, loopback: true)
    let done = expectation(description: "Both refreshes succeeded")
    done.expectedFulfillmentCount = 2
    var clients: [UsageFetch] = []
    server.status = { [weak server] status in
      guard status == "Listening", let port = server?.port else { return }
      peer.port = port.rawValue
      for _ in 0..<2 {
        let fetch = UsageFetch(peer: peer)
        clients.append(fetch)
        fetch.start(timeout: 5) { report in
          XCTAssertNotNil(report)
          done.fulfill()
        }
      }
    }
    server.start { $0(UsageReport()) }
    wait(for: [done], timeout: 7)
    server.stop()
    clients.forEach { $0.cancel() }
  }

  func testCancelledRetestCannotPublishResult() throws {
    var peer = UsagePeer(host: "127.0.0.1", port: 0, label: "test")
    let server = try UsagePublisher(peer: peer, loopback: true)
    let done = expectation(description: "Retest cancelled while report in flight")
    var fetch: UsageFetch?
    server.status = { [weak server] status in
      guard status == "Listening", let port = server?.port else { return }
      peer.port = port.rawValue
      let candidate = UsagePeer(host: peer.host, port: peer.port, label: "replacement")
      XCTAssertFalse(candidate.matchesSource(peer))
      var moved = peer
      moved.host = "new.local"
      XCTAssertTrue(moved.matchesSource(peer))
      XCTAssertFalse(moved.matchesSource(candidate))
      fetch = UsageFetch(peer: peer)
      fetch?.start { _ in XCTFail("Cancelled fetch delivered a callback") }
    }
    server.start { reply in
      fetch?.cancel()
      reply(UsageReport())
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { done.fulfill() }
    }
    wait(for: [done], timeout: 5)
    server.stop()
  }
}

extension UsageSharingTests {
  func testSharedListener() throws {
    let grants = (0..<2).map { UsagePeer(host: "127.0.0.1", port: 0, label: String($0)) }
    let server = try UsagePublisher(grants: grants, loopback: true)
    let done = expectation(description: "two grants and mismatched credentials")
    done.expectedFulfillmentCount = 3
    var clients: [UsageFetch] = []
    var reads = 0
    server.status = { [weak server] state in
      guard state == "Listening", let port = server?.port else { return }
      var wrong = grants[0]
      wrong.secret = grants[1].secret
      for var peer in grants + [wrong] {
        peer.port = port.rawValue
        let fetch = UsageFetch(peer: peer)
        clients.append(fetch)
        fetch.start(timeout: 5) { report in
          XCTAssertEqual(
            report != nil, grants.contains(where: { $0.secret == peer.secret && $0.id == peer.id }),
            peer.label)
          done.fulfill()
        }
      }
    }
    server.start { reply in
      reads += 1
      reply(UsageReport())
    }
    wait(for: [done], timeout: 7)
    XCTAssertEqual(reads, 2)
    server.stop()
    clients.forEach { $0.cancel() }
  }
}

extension UsageSharingTests {
  func testLegacyMigrationPreservesAllKeysAndPortOverrides() throws {
    struct Legacy: Encodable { let grants, sources: [UsagePeer] }
    let peers = (14335...14342).map {
      UsagePeer(host: "studio.local", port: UInt16($0), label: String($0))
    }
    let data = try JSONEncoder().encode(Legacy(grants: peers, sources: peers))
    var config = try JSONDecoder().decode(UsageConfiguration.self, from: data)
    XCTAssertEqual(config.port, 14335)
    XCTAssertEqual(config.grants.map(\.id), peers.map(\.id))
    XCTAssertEqual(config.grants.map(\.secret), peers.map(\.secret))
    XCTAssertTrue(config.grants.allSatisfy { $0.port == 14335 })
    XCTAssertEqual(config.sources.map(\.secret), peers.map(\.secret))
    XCTAssertEqual(config.sources.last?.legacyPort, 14342)
    XCTAssertNil(config.sources.first?.legacyPort)
    config.setPort(25350)
    let saved = try JSONDecoder().decode(
      UsageConfiguration.self, from: JSONEncoder().encode(config))
    XCTAssertEqual(saved.port, 25350)
    XCTAssertEqual(saved.sources, config.sources)
    for (before, grant) in zip(peers, saved.grants) {
      let invitation = try UsagePeer.parse(grant.code)
      XCTAssertEqual(invitation.port, 25350)
      XCTAssertEqual(invitation.id, before.id)
      XCTAssertEqual(invitation.secret, before.secret)
    }
    XCTAssertFalse(saved.grants[0].matchesSource(saved.grants[1]))
    XCTAssertThrowsError(try UsagePublisher(grants: []))
  }

  func testUsagePortValidation() throws {
    for invalid in ["", "0", "65536", "-1", "443", "18443", "a"] {
      XCTAssertThrowsError(try UsageConfiguration.parsePort(invalid))
    }
    XCTAssertEqual(try UsageConfiguration.parsePort(" 14335 "), 14335)
    XCTAssertEqual(try UsageConfiguration.parsePort("65535"), 65535)
    XCTAssertEqual(UsageConfiguration().port, 14335)
  }
}

extension UsageSharingTests {
  func testAllEightCredentialsOnSamePort() throws {
    let grants = (0..<8).map { UsagePeer(host: "127.0.0.1", port: 0, label: String($0)) }
    let server = try UsagePublisher(grants: grants, loopback: true)
    let done = expectation(description: "All eight grants authenticated")
    done.expectedFulfillmentCount = grants.count
    var clients: [UsageFetch] = []
    server.status = { [weak server] status in
      guard status == "Listening", let port = server?.port else { return }
      for var peer in grants {
        peer.port = port.rawValue
        let client = UsageFetch(peer: peer)
        clients.append(client)
        client.start { report in
          XCTAssertNotNil(report, peer.label)
          done.fulfill()
        }
      }
    }
    server.start { $0(UsageReport()) }
    wait(for: [done], timeout: 18)
    server.stop()
    clients.forEach { $0.cancel() }
  }
}

extension UsageSharingTests {
  func testImportedLegacyCodeSurvivesReceiverRestartAndPublisherUpgrade() throws {
    let old = UsagePeer(host: "studio.local", port: 14336, label: "studio.local")
    let imported = try UsagePeer.parse(old.code)
    let legacy = try JSONDecoder().decode(
      UsageReport.self,
      from: JSONEncoder().encode(UsageReport()))
    var config = UsageConfiguration()
    config.sources = [imported.verifiedSource(report: legacy, imported: true)]
    let restored = try JSONDecoder().decode(
      UsageConfiguration.self, from: JSONEncoder().encode(config))
    let source = try XCTUnwrap(restored.sources.first)
    XCTAssertEqual(source.port, 14335)
    XCTAssertEqual(source.legacyPort, 14336)
    XCTAssertEqual(source.id, old.id)
    XCTAssertEqual(source.secret, old.secret)
    let migrated = source.verifiedSource(report: UsageReport(sharedListener: true), imported: false)
    XCTAssertEqual(migrated.port, 14335)
    XCTAssertNil(migrated.legacyPort)
    XCTAssertNil(migrated.upgradeCandidate)
    XCTAssertEqual(migrated.secret, old.secret)
  }

  func testModernOrExplicitPortsAreNeverRemappedAfterSuccess() throws {
    for port in [14335, 14336, 14342, 25400] {
      let peer = UsagePeer(host: "server.local", port: UInt16(port), label: "server.local")
      XCTAssertEqual(
        peer.verifiedSource(report: UsageReport(sharedListener: true), imported: true), peer)
      XCTAssertEqual(peer.verifiedSource(report: UsageReport(), imported: false), peer)
    }
  }
}
