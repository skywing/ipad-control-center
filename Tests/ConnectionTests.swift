import Network
import XCTest

@testable import Core

final class ConnectionTests: XCTestCase {
  func testPairing() {
    let p = Pairing()
    XCTAssertEqual(Pairing.parse(p.code), p)
    XCTAssertNil(Pairing.parse("ICC1.bad.code"))
    XCTAssertNil(Pairing.parse(p.code + "!"))
  }
  func testTransport() throws { try loopback(valid: true) }
  func testRejectWrongKey() throws { try loopback(valid: false) }
  func loopback(valid: Bool) throws {
    let done = expectation(description: "Round trip")
    let pair = Pairing()
    let params = pair.parameters
    params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
    let listener = try NWListener(using: params)
    var server: Link?
    var client: Link?
    var finished = false
    listener.newConnectionHandler = { connection in
      server = Link(connection)
      server?.received = { packet in
        XCTAssertTrue(valid)
        XCTAssertEqual(packet.page, .control)
        server?.send(Packet(feedback: "OK"))
      }
      server?.start()
    }
    listener.stateUpdateHandler = { state in
      guard case .ready = state, let port = listener.port else { return }
      let conn = NWConnection(
        host: "127.0.0.1", port: port,
        using: valid ? pair.parameters : Pairing(id: pair.id).parameters)
      client = Link(conn)
      client?.ready = { client?.send(Packet(page: .control)) }
      client?.received = { packet in
        XCTAssertTrue(valid)
        XCTAssertEqual(packet.feedback, "OK")
        finished = true
        done.fulfill()
      }
      client?.ended = {
        if !finished {
          XCTAssertFalse(valid)
          done.fulfill()
        }
      }
      client?.start()
    }
    listener.start(queue: .main)
    wait(for: [done], timeout: 8)
    finished = true
    client?.stop()
    server?.stop()
    listener.cancel()
  }
}
