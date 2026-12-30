#if os(macOS)
  import Foundation
  import Network
  import CryptoKit

  // One independent credential per receiving Mac. The invitation cannot be
  // parsed as an iPad pairing code. Only a nonsecret ID is used as TLS identity.
  struct UsagePeer: Codable, Identifiable, Equatable {
    var id = UUID()
    var secret = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    var host: String
    var port: UInt16
    var label: String
    var legacyPort: UInt16?
    var identity: String { "usage-v1-" + id.uuidString }
    var parameters: NWParameters {
      Pairing.parameters(secret: secret, identityName: identity)
    }
    var code: String { "ICU1|\(host)|\(port)|\(id.uuidString)|\(secret.base64EncodedString())" }

    func matchesSource(_ other: Self) -> Bool { id == other.id }

    // The invitation format predates configurable ports. Only migrate a
    // legacy-range invitation after authenticating the publisher.
    var upgradeCandidate: Self? {
      guard (14336...14342).contains(port) else { return nil }
      var updated = self
      updated.legacyPort = port
      updated.port = UsageConfiguration.defaultPort
      return updated
    }

    func verifiedSource(report: UsageReport, imported: Bool) -> Self {
      if imported, report.sharedListener != true, let upgraded = upgradeCandidate {
        return upgraded
      }
      var verified = self
      verified.legacyPort = nil
      return verified
    }

    static func parse(_ input: String) throws -> Self {
      let fields = input.trimmingCharacters(in: .whitespacesAndNewlines)
        .components(separatedBy: "|")
      guard fields.count == 5, fields[0] == "ICU1",
        (1...253).contains(fields[1].utf8.count),
        fields[1].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || ".-".contains($0)) }),
        let port = UInt16(fields[2]), port >= 1024,
        let id = UUID(uuidString: fields[3]), let secret = Data(base64Encoded: fields[4]),
        secret.count == 32
      else { throw Problem("Paste a usage sharing code from the other Mac.") }
      return Self(id: id, secret: secret, host: fields[1], port: port, label: fields[1])
    }
  }

  struct UsageConfiguration: Codable {
    static let defaultPort: UInt16 = 14335
    var grants: [UsagePeer] = []
    var sources: [UsagePeer] = []
    private(set) var port = defaultPort

    init() {}

    static func parsePort(_ text: String) throws -> UInt16 {
      guard let value = UInt16(text.trimmingCharacters(in: .whitespacesAndNewlines)),
        value >= 1024, value != 18443
      else { throw Problem("Use port 1024–65535. Port 18443 is reserved for oMLX.") }
      return value
    }

    mutating func setPort(_ value: UInt16) {
      port = value
      for index in grants.indices { grants[index].port = value }
    }

    init(from decoder: Decoder) throws {
      let fields = try decoder.container(keyedBy: CodingKeys.self)
      grants = try fields.decode([UsagePeer].self, forKey: .grants)
      sources = try fields.decode([UsagePeer].self, forKey: .sources)
      let saved = try fields.decodeIfPresent(UInt16.self, forKey: .port)
      if saved == nil {
        // Old receivers may be upgraded before their publishers. Keep the
        // old port as a fallback until a verified report arrives on 14335.
        sources = sources.map { $0.upgradeCandidate ?? $0 }
      }
      setPort(try Self.parsePort(String(saved ?? Self.defaultPort)))
    }
  }

  // The publisher never reads a command or a Packet. Each authenticated
  // connection receives exactly one length-prefixed local report and closes.
  final class UsagePublisher {
    static let maximum = 4 * 1024 * 1024
    private let listener: NWListener
    private var clients: [UUID: NWConnection] = [:]
    private var nextAllowed = DispatchTime.now()
    private var stopped = false
    var status: (String) -> Void = { _ in }
    var port: NWEndpoint.Port? { listener.port }

    convenience init(peer: UsagePeer, loopback: Bool = false) throws {
      try self.init(grants: [peer], loopback: loopback)
    }
    init(grants: [UsagePeer], loopback: Bool = false) throws {
      guard let peer = grants.first, grants.allSatisfy({ $0.port == peer.port }) else {
        throw Problem("All usage grants must share a port.")
      }
      let params = Pairing.parameters(credentials: grants.map { ($0.secret, $0.identity) })
      if loopback { params.requiredInterfaceType = .loopback }
      listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: peer.port) ?? .any)
    }

    func start(read: @escaping (@escaping (UsageReport) -> Void) -> Void) {
      listener.stateUpdateHandler = { [weak self] state in
        guard let self, !self.stopped else { return }
        switch state {
        case .ready: self.status("Listening")
        case .failed, .waiting: self.status("Unavailable. Check the port and network.")
        default: break
        }
      }
      listener.newConnectionHandler = { [weak self] client in
        guard let self, !self.stopped, self.clients.count < 8 else {
          client.cancel()
          return
        }
        let id = UUID()
        self.clients[id] = client
        client.stateUpdateHandler = { [weak self, weak client] state in
          guard let self, let client, self.clients[id] != nil else { return }
          switch state {
          case .ready:
            // Space authenticated requests out instead of reporting a healthy Mac
            // as offline. The connection cap and deadline bound the wait.
            let slot = max(DispatchTime.now(), self.nextAllowed)
            self.nextAllowed = slot + 1
            DispatchQueue.main.asyncAfter(deadline: slot) { [weak self, weak client] in
              guard let self, let client, self.clients[id] != nil else { return }
              read { [weak self, weak client] report in
                guard let self, let client, self.clients[id] != nil else { return }
                var payload = report
                payload.sharedListener = true
                guard payload.valid(at: Date()), let data = try? JSONEncoder().encode(payload),
                  data.count <= Self.maximum
                else {
                  self.close(id)
                  return
                }
                var size = UInt32(data.count).bigEndian
                let frame = withUnsafeBytes(of: &size) { Data($0) } + data
                client.send(
                  content: frame, contentContext: .finalMessage, isComplete: true,
                  completion: .contentProcessed { [weak self] _ in self?.close(id) })
              }
            }
          case .failed, .cancelled, .waiting: self.close(id)
          default: break
          }
        }
        client.start(queue: .main)
        DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in self?.close(id) }
      }
      listener.start(queue: .main)
    }
    private func close(_ id: UUID) { clients.removeValue(forKey: id)?.cancel() }
    func stop() {
      stopped = true
      listener.cancel()
      for id in Array(clients.keys) { close(id) }
    }
    deinit { stop() }
  }

  // All callbacks and timeouts are serialized on the main queue.
  final class UsageFetch {
    let peer: UsagePeer
    private let connection: NWConnection
    private var completion: ((UsageReport?) -> Void)?
    init(peer: UsagePeer) {
      self.peer = peer
      connection = NWConnection(
        host: NWEndpoint.Host(peer.host),
        port: NWEndpoint.Port(rawValue: peer.port)!, using: peer.parameters)
    }
    func start(timeout: Double = 15, completion: @escaping (UsageReport?) -> Void) {
      self.completion = completion
      connection.stateUpdateHandler = { [weak self] state in
        guard let self, self.completion != nil else { return }
        switch state {
        case .ready:
          self.read(4) { client, header in
            let size = header.reduce(0) { ($0 << 8) | Int($1) }
            guard (1...UsagePublisher.maximum).contains(size) else {
              client.finish(nil)
              return
            }
            client.read(size) { client, payload in
              guard let report = try? JSONDecoder().decode(UsageReport.self, from: payload),
                report.valid(at: Date())
              else {
                client.finish(nil)
                return
              }
              client.finish(report)
            }
          }
        case .waiting, .failed, .cancelled: self.finish(nil)
        default: break
        }
      }
      connection.start(queue: .main)
      DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.finish(nil) }
    }
    private func read(_ count: Int, then: @escaping (UsageFetch, Data) -> Void) {
      connection.receive(minimumIncompleteLength: count, maximumLength: count) {
        [weak self] data, _, _, err in
        guard let self, self.completion != nil else { return }
        guard err == nil, let data, data.count == count else {
          self.finish(nil)
          return
        }
        then(self, data)
      }
    }
    // A deliberate cancellation must not publish a result or mark the peer offline.
    func cancel() {
      completion = nil
      connection.cancel()
    }
    private func finish(_ result: UsageReport?) {
      let done = completion
      completion = nil
      connection.cancel()
      done?(result)
    }
    deinit { connection.cancel() }
  }
#endif
